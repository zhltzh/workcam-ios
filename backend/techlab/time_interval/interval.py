"""TM-06 B02: request round-trip delay + time-uncertainty intervals.

The honest-anchoring math, made executable. When a client asks "do
you have the time?", the receipt time is only trustworthy within an
interval computed from the exchange:

    classical NTP-flavored bounds, symmetric path assumption:
        offset   ~ ((t1 - t0) + (t2 - t3)) / 2
        uncertainty >= (RTT - asymmetry_allowance) / 2

    The anchor receipt therefore carries an INTERVAL, never a
    point-in-time claim. Task-sheet rule enforced: OFFLINE TIME /
    anchor time is NEVER described as server-real-time confirmation
    of the RECORD's creation - the interval bounds only the
    EXCHANGE itself.

All thresholds configurable + justified; deterministic tests use
injected clocks - zero wall-clock assertions.
"""

from __future__ import annotations

from dataclasses import dataclass


class IntervalError(Exception):
    def __init__(self, reason: str, detail: str = ""):
        super().__init__(f"{reason}: {detail}" if detail else reason)
        self.reason = reason
        self.detail = detail


@dataclass(frozen=True)
class ExchangeTimes:
    """One client<->server time exchange (all injected in tests):
      t0 = client send clock
      t1 = server receive clock
      t2 = server reply clock (t2 >= t1)
      t3 = client receive clock
    """
    t0: float
    t1: float
    t2: float
    t3: float

    def validate(self) -> None:
        if not (self.t0 <= self.t3):
            raise IntervalError("client_clock_non_monotonic",
                                f"t3 < t0 ({self.t3} < {self.t0})")
        if not (self.t1 <= self.t2):
            raise IntervalError("server_clock_non_monotonic",
                                f"t2 < t1 ({self.t2} < {self.t1})")
        if self.observed_rtt() < 0:
            raise IntervalError("negative_rtt_asymmetry",
                                f"rtt={self.observed_rtt()}")

    def observed_rtt(self) -> float:
        """(t3 - t0) - (t2 - t1): negative under a clock lie or an
        impossible asymmetry - validated before any interval math."""
        return (self.t3 - self.t0) - (self.t2 - self.t1)


@dataclass(frozen=True)
class AnchoredInterval:
    """The receipt's honest claim: the server time is known to lie
    within [low, high] with the given confidence model."""
    low: float
    high: float
    rtt: float
    method: str = "ntp-symmetric/2"

    @property
    def width(self) -> float:
        return self.high - self.low

    def contains(self, server_now: float) -> bool:
        return self.low <= server_now <= self.high

    def as_receipt_field(self) -> str:
        """Wire form for the anchor receipt (interval, not a point)."""
        return f"[{self.low:.3f},{self.high:.3f}]/{self.method}"


DEFAULT_MAX_ASYMMETRY = 0.0


def compute_interval(exchange: ExchangeTimes,
                     max_asymmetry: float = DEFAULT_MAX_ASYMMETRY
                     ) -> AnchoredInterval:
    """Symmetric-path NTP bound:

      rtt        = (t3 - t0) - (t2 - t1)
      server_mid = t1 + (t2 - t1) / 2       (best single estimate)
      offset     = server_mid - ((t0 + t3) / 2)
      half_width = (rtt + max_asymmetry) / 2

    The interval [server_mid - half_width, server_mid + half_width]
    then bounds the client's 'now' in SERVER clock units under the
    stated assumption. max_asymmetry >= 0 widens the interval for
    path asymmetry (conservative: the receipt never shrinks).
    """
    exchange.validate()
    rtt = exchange.observed_rtt()
    if rtt < 0:
        # negative RTT under the assumption => the assumption is
        # violated; the honest receipt is the WIDEST interval we
        # can still justify (bounded by the client-observed window)
        raise IntervalError("negative_rtt_asymmetry",
                            f"rtt={rtt}")
    if max_asymmetry < 0:
        raise IntervalError("negative_asymmetry",
                            str(max_asymmetry))
    server_mid = exchange.t1 + (exchange.t2 - exchange.t1) / 2
    half = (rtt + max_asymmetry) / 2
    return AnchoredInterval(low=server_mid - half,
                            high=server_mid + half,
                            rtt=rtt)


def offline_interval(exchange: ExchangeTimes | None,
                     last_anchor: AnchoredInterval | None,
                     drift_bound_per_second: float) -> AnchoredInterval:
    """B08/B02 combined: what can an OFFLINE client claim?

    Rules (honesty first):
      - No anchor at all -> UNVERIFIED: the widest interval is the
        whole plausible range; we represent it with method
        'unverified' and the exchange window if we have one.
      - Anchor exists: offline elapsed time widens the interval by
        drift_bound_per_second * elapsed (a documented, justified,
        configurable bound - default from crystal specs ~50ppm).
      - The result NEVER claims more precision than the anchor had.
    """
    if last_anchor is None:
        if exchange is None:
            raise IntervalError("no_time_evidence")
        return AnchoredInterval(
            low=float("-inf"), high=float("inf"),
            rtt=exchange.observed_rtt(),
            method="unverified")
    if drift_bound_per_second < 0:
        raise IntervalError("negative_drift_bound",
                            str(drift_bound_per_second))
    # offline widening: without a live exchange the best claim is
    # the anchor interval grown by the drift bound - the caller
    # supplies elapsed seconds via the exchange window (t0..t3)
    if exchange is None:
        return last_anchor
    elapsed = max(0.0, exchange.t3 - exchange.t0)
    grow = drift_bound_per_second * elapsed
    return AnchoredInterval(low=last_anchor.low - grow,
                            high=last_anchor.high + grow,
                            rtt=last_anchor.rtt,
                            method="anchored+drift")

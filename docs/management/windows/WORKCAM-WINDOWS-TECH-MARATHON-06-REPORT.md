# WORKCAM-WINDOWS-TECH-MARATHON-06 · 研发报告（第一夜，进行中）

基线：`dev/windows-tm06`（自 `528f0a5`；RC4 `01a70c3` 与 RC5 定义未动）
状态源：`docs/management/windows/TECH-MARATHON-06-STATUS.json`
推送：`a719b19..1ee8042`（远端同步；bundle `dev-windows-tm06-night1` verify OK）

## 150 项状态（本夜冲刺后）

| 状态 | 初值 | 当前 |
|---|---|---|
| DESKTOP_VERIFIED | 66（继承引用） | **81** |
| IN_PROGRESS | 48 | 43 |
| NOT_STARTED | 36 | 26 |

## A 队列可信证据协议（9/15 收口——一夜建成核心）

| 项 | 交付 |
|---|---|
| A02/A03 | **WorkCam-Sig-v2-CANDIDATE**：C01 审计缺口逐一封堵（location_source/fix_time 签署、missing_reason 签署诚实缺席、时间信任标签显式、连拍会话签署）；逐字段篡改证明覆盖（34 tests） |
| A04/A05 | 跨语言序列化向量 24 例：Unicode/浮点边界/null/ISO-8601/字段序；hashlib==OpenSSL 同字节双证。**钉定历史语法事实：-0.0 保留符号**（Mac 移植若坍缩负零将对历史证据验签失败——向量先行防住） |
| A06/A07 | 版本网关：域行嗅探先于正文解释；未知版本解析为数据但**按名拒签**；v1/v1.1 走既有可信验证器，export 字节精确可第三方复验；candidate 车道处处标注 |
| A08 | 三版覆盖矩阵（每格引用可执行证据） |
| A10/A11 | RFC-6962 风格 Merkle + 包含证明（2..17 规模全叶验证、篡改永不通过）；链检查器（缺口=命名 missing_record 拒绝、checkpoint=head+tail+root） |

## B 队列时间与定位（4 项收口）

B02 RTT/不确定区间（收据携带**区间永非点**、离线漂移放大单调、无锚=诚实 unverified-infinite）；B05/B06 时钟回拨/前跳（单调晶格纪律、wall 静默直到显式重锚）；B14 坐标跳变/速度提示（1.4/33.3 m/s 阈值有据、dt≤0 永不猜测、advisory-only）。

## C 队列设备身份（C11 收口 + v16 迁移）

App Attest 服务端真实 HTTP 端点（challenge/complete/assertion/state over W009 身份层）。**诚实词表写进 schema CHECK 约束**：attest_state 只能是 `server_checks_passed`，永不 `apple_attested`；cert-chain 步骤显式 deferred（Apple root 在验证者侧）；合成材料永不计为真机证明。**测试即发现**：模块级 store 是服务器状态——共享 key hash 在测试间泄漏，首轮即抓到，逐测试 key 隔离修复。

## 门禁抓到的真实合同漂移

引入 4 个 attest 路由后 W026 OpenAPI 门禁立刻失败（live != repo）——按设计工作。修复方式本身是教训：repo 拷贝带手工 enrichment（marker + security 注解），全量重导出会摧毁它们（第一次尝试确实失败）；改为**补丁式**更新 + 计数表更新（79 paths/92 ops）。全量 1898/0。

## 实际执行测试

- **Python**：1898 passed / 3 skipped / 0 failed（+142 本夜新增：v2 候选 34、序列化 30、网关 10、Merkle 14、区间 16、时钟 14、跳变 13、attest HTTP 11 及回归）
- **门禁**：OpenAPI 合同 13/13（含新面）；升级矩阵 v1..**v16** 14/14
- 关键套件连跑 2 遍全稳定；零 wall-clock 断言

## 生产缺陷

本夜无新增生产缺陷（缺陷 #1-#7 均有回归测试在位）；发现并修复两处测试基础设施问题（attest store 泄漏、OpenAPI 重导出破坏 enrichment）。

## RC6 实验池（新）

v2 协议候选、attest 端点、C12 绑定候选、D10/E12 实验——逐项晋升、证据引用、隔离解除须与稳定测试同 commit。

## 剩余（诚实）

26 NOT_STARTED（A12-A15、B03/B04/B07/B08/B12/B15、C05-C10 部分、D01/D10/D13/D15、E02/E10-E12/E14/E15、F04、J04 已建）+ 43 命名续片。C13（attest 诚实状态）与 C11 天然衔接为下一步。

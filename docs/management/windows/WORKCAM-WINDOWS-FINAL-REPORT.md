# WORKCAM-WINDOWS-FINAL-REPORT

日期：2026-11-29 · 分支：`dev/windows-final-rc1` ·
**冻结标签：`WINDOWS-FINAL-RC1`**
这是 Windows 端最后的大规模集中开发报告。

## 1. 历史 400 项 + 后续工作包的唯一状态对账

- **TM-RECONCILED-LEDGER.json**：400 行、0 重复、34 条可审计
  继承边、三矩阵 match=True（TM-04 103 DV / TM-05 45 DV /
  TM-06 83 DV + IS 16 DV，独立命名空间）。
- **CAPABILITY-REGISTRY.json**：37 项去重能力，最终词表状态
  ——24 DESKTOP_VERIFIED、2 LIVE_HTTP_VERIFIED、2
  MAC_INTEGRATION_PENDING、1 DEVICE_PENDING、5 EXPERIMENTAL、
  2 REVIEW_REQUIRED、1 BLOCKED。
- **FINAL-OFFENSIVE-01 矩阵**：120 项收口包，冻结时
  85 DV / 22 IP / 12 NS / 1 REVIEW_REQUIRED（B10 v2 审查包
  按定义为 REVIEW_REQUIRED）。
- 未完成项全部如实标注于 **FINAL-A09-BLOCKERS.md**
  （10 项真阻塞 + 各自的解锁路径）。

## 2. 实际完成的产品能力（最终清单见注册表）

**稳定交付（Mac 直接采用）**：8 目标 WorkCamCore（零外部
依赖）、同步 SDK（outbox/四决策冲突解决/HTTP 恢复表/原子
游标）、证据 v1/v1.1 可信服务 + 版本网关 + Merkle 基座、
CaptureContext + 时间/定位组件（区间数学/时钟完整性/时区
隔离/跳变提示）、attest 服务端（4 个 live 端点 + v16）、
测量核心 + 校准统计、业务规则 + 位置层级 + 四大业务闭环、
六种报告引擎 + 12 份真实 PDF + ZIP V2/ZIP64 + W018 通路、
权益/宽限/可携带模型、完整 Mac 交接集。

## 3. 最新真实测试

- **Python：1943 passed / 3 skipped / 0 failed**（exit 0）
- **Swift：288 tests / 0 failures**（Windows 6.4.3 真实执行）
- **门禁：CANDIDATE GATE: PASSED**（14 项全过）
- **干净克隆：44/44 交付物完整**
- **OSV 真实扫描：0 已知漏洞**（39 组件，经代理）

## 4. 生产缺陷（全部修复 + 回归测试在位）

1. 空白 note 绕过必填验证门（两侧）
2. NaN/Inf 测量绕过验证门（两侧）
3. derivatives 下载完整性裸 assert（python -O 下失效）
4. quality_gate 迁移计数硬编码
5. evidence-link UNIQUE 冲突裸泄漏 500
6. APIClient detail 信封不解包（错误码全丢）
7. APIClient 吞没 CancellationError（取消被当网络故障重试）

另修复 2 处 flake（MutableClock 语义、race 观察协议）与
2 处测试基建问题（attest store 泄漏、OpenAPI 重导出破坏
enrichment——门禁当场抓住）。

## 5. 可信证据协议（审查材料）

**final-b10-v2-review-package.md**：五项决策点 + 兼容合同 +
诚实边界。**D04 Apple 官方协议核对**：nonce 公式与 Apple
规范一致（唯一一处"我们的约定即他们规则"——字节级验证）；
cert-chain 按设计延后；App ID 与断言签名验证是诚实开放的
缺口（需 Mac 材料）。跨语言签名矩阵三臂完整
（Python↔OpenSSL 二进制↔Swift 字节合同）。
**-0.0 历史语法钉定**在序列化向量中。

## 6-9. 组件分组

时间/定位（TIMELOCATION-CORE-PACKAGE.md）、attest 服务端
（cookbook + D04）、测量（MEASUREMENT-CORE-PACKAGE.md）、
图像/业务/报告（各自的打包记录与 44 项克隆清单）——全部
见 manifest 的 17 组件 + FINAL 文档集。

## 10. 最终组件清单

稳定：manifest 17 组件（钉至 tag）。实验隔离：
WorkCamEnterprise target、techlab（registration/merkle
采用面/C2PA/TSA/LTV）、v2 candidate 车道。
**未经命名评审，任何实验能力不进入稳定默认。**

## 11. Windows 最终固定 SHA

**标签 `WINDOWS-FINAL-RC1`**（dev/windows-final-rc1 分支顶点）
RC4 `01a70c3` 祖先关系保持。历史 bundle：
tm06-night1/night2、is-sprint、final 系列（全部 verify OK）。

## 12-13. Mac 接入与真机待办

一键接入：`mac-intake-onecommand.sh`（四行 PASS/FAIL 回报）
待 Mac 执行一次。真机清单：KEY-03 DEVICE_PENDING 各项、
attest 真设备流（cookbook 指引）、OCR 精度（108 样本集）、
LiDAR 校准 CSV、v2 评审（五决策点）——全部列于阻塞清单。

## 14. 安全/性能/迁移/门禁

敏感扫描三路通过、ZIP 安全、隔离检查、perf 基线 +
回归门禁、soak 三档零错误、迁移 v1..v16 矩阵 14/14。

## 15. 真实阻塞

见 FINAL-A09-BLOCKERS.md（10 项 + 解锁路径，无隐藏无虚报）。

## 16. 推送与备份

远端与本地同步（经代理推送）；Git Bundle 六份验证通过。
**此后 Windows 端停止扩张研发范围，转入 Mac 集成支持、
缺陷修复与最终验收。**

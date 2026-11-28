# WORKCAM-WINDOWS-TECH-MARATHON-05 · 研发报告（第一夜，进行中）

基线：`dev/windows-tm05`（自 `4fbb766` 创建；RC4 冻结 `01a70c3` 未动）
状态源：`docs/management/windows/TECH-MARATHON-05-STATUS.json`
推送：`c62337f..2fa0d5c`（远端同步，经本机代理）

## 100 项状态（本夜三冲刺后）

| 状态 | 初值 | 当前 |
|---|---|---|
| DESKTOP_VERIFIED | 35（继承引用） | **45** |
| IN_PROGRESS | 50 | 47 |
| NOT_STARTED | 14 | 7 |
| BLOCKED（Docker，如实） | 1 | 1 |

## Mac KEY-03 第一批交付（稳定组件，立即接入）

1. **CaptureContext（C02）**：`capture-context/1` wire schema——照片 ID、capture session（连拍隔离）、设备声明时间（显式信任标签）、定位 present 或 missing-with-reason（永不假零/静默 nil）、上报设备型号。前向兼容规则：未知 schema 解析为数据但**拒绝签名**。签名门拒绝全部命名。
2. **定位快照与新鲜度（C03）**：fixTime 与快门时刻分离；freshness 阶梯（≤15s fresh / ≤60s 标注 acceptable / 超过 stale；未来 fix 与缺 fix = unknown_age，时钟回拨免疫）——**advisory only**，永不删除/降级。连拍隔离：复用 fix 单调老化。16 个跨语言共享向量（Python 7 + Swift 13 双侧对拍，合同不可漂移）。
3. **App Attest 服务端准备（C07）**：单次过期 attestation challenge（15s skew 头寸）、nonce 派生单源、严格单调 assertion counter（重放/回滚命名拒绝、拒绝不污染状态）、sandbox/production 隔离、机器可读验证合同（证明分离显式）。诚实边界：cert-chain 步骤仅合同（Apple root 在验证者侧）；合成 fixture 永不描述为真实设备证明。
4. **签名覆盖审计（C01）**：可执行审计——逐字段篡改实验证明被签字段列表与链外依赖（public_key 篡改检测 = 已签链 + key registry）。缺口路由至 C04（gps source/fix-time 未被 v1.1 签名；双时间戳皆设备声明）。

## F 队列极端场景可靠性（6/10 收口）

| 项 | 验收事实 |
|---|---|
| F02 | 原图已存未签名：registered-unverified 诚实状态；恢复验证恰一次；跨照片材料拒绝且零状态变化；**缺陷 #7 在此被发现** |
| F03 | 签名已验未关联：验证事实关于照片而非业务声明；role link 恢复恰一次 |
| F04 | ACK 丢失重发收敛：一个原图、字节不变、元数据 replay=duplicate、恰一行 |
| F05 | 提交后断连：全批重放全 duplicate，恰一项目+一 issue |
| F06 | 双现实：传输层 flap 收敛依赖链（真实 offline 命中 + 重试轮次）；receipt 层 typed 拒绝路由 .conflict 不拖累同批 |
| F07 | 时钟回拨存为 DATA 非 fact；离线排队重放经账本收敛；单冲突不阻塞独立操作 |

## 新发现并修复的生产缺陷（#7，累计第 7 个）

`create_evidence_link`（app/api/mvp.py）：(photo_id, evidence_reference) UNIQUE 冲突裸泄漏 500 IntegrityError——photo_register 早已修过的 W006 反例在此漏网。修复：同 reference+同 type 幂等重放现有 link；同 reference+异 type = typed 409 `reference_conflict`。回归：F02/F03 套件内建 + 既有 originals/W013 套件 33/33 零回归。

## 实际执行测试（全部真实）

- **Python**：1756 passed / 3 skipped / 0 failed（全量；本轮新增 46 项 TM-05 测试）
- **Swift**：270 tests / 0 failures（Windows 6.4.3 真实执行；本轮新增 16 项）
- F02/F03 套件连跑两遍、F06 连跑三遍、C07 连跑两遍——全部稳定
- 全程零 wall-clock 断言（时钟全部注入）

## 剩余（7 项 NOT_STARTED）

C04（新协议候选）、C09（Merkle/链尾截断文档）、D07/D09/D10 测量三件、E07/E10 图像两件、B03（API 兼容检查工具）——按优先级排队中。47 项 IN_PROGRESS 为继承验证工作的命名续片。

## 诚实声明

- cert-chain 验证仅是合同；合成材料不是设备证明
- 新签名协议（C04）候选晋升需 Mac + 总控审核
- Windows 无 LiDAR；测量精度声明等 Mac 校准数据
- Docker 保持 BLOCKED（本机无 Docker Desktop；脚本级部署测试待 A16）

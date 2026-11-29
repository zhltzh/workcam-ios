# WORKCAM-WINDOWS-TM06-INTEGRATION-SPRINT · 研发报告

基线：`dev/windows-tm06`（自 `10093f5`；RC4 `01a70c3` 未动，RC5/RC6 池定义在案）
推送：`dbae22c..29fad22`（远端同步；manifest 钉 `29fad22`）

## 状态核对（用户要求项）

- TM-06 矩阵 400 行：150 项（83 DV / 43 IP / 24 NS）+ IS 30 项单独命名空间
  （16 DV / 12 IP / 2 NS）——**对账台账零重复、34 条继承边、三矩阵 match=True**
- "42续片+24未启动之外的剩余1项"：实际 IN_PROGRESS 为 43（如实记录，非 42）
- Swift 全量：**288 tests / 0 failures**（含跨语言签名字节合同 3 件）
- Python 全量：**1923 passed / 0 failed**；门禁 12/12；升级矩阵 v1..v16

## 六组交付

### 第一组 V2 签名协议（IS01-03 收口）
**真实跨语言签名往返**：Python (cryptography/OpenSSL lib) 对 v2 canonical bytes 签名 → **OpenSSL 二进制**（Git 自带 3.5.7，独立使用路径，显式定位——PATH 无 openssl）以 `openssl dgst -verify` 验签同一 DER → **Swift 从字段重建 canonical bytes 字节级一致**（payload b64 + SHA-256 双重对拍）。篡改在两层证明：字节层（Swift）+ 真实签名层（Python/openssl）。向量自含（bytes+digest+DER+r/s+pubkey）落盘供 Mac 审查。

### 第二组 Apple 设备证明（IS07/10 收口）
服务端四端点已 live（v16 迁移 + OpenAPI 门禁 79 paths/92 ops）；**IS10 联调 cookbook**：唯一公式（nonce = SHA-256(challenge||key_hash)，字节序是常见失败点）、命名拒绝故障表（每个 400/409 的客户端动作）、curl 级 triage；诚实词表三处钉死（响应 note / schema CHECK / AttestationDisplay Swift 模型）。**没有真实 Apple 证明 → 永远 server_checks_passed / NOT_ATTESTED**。

### 第三组 Mac 集成加速（IS12/17 收口）
**Mac Integration Dashboard**（从活 git 树生成）：7 模块 × 接口/Mac 侧状态/接入判定/诚实缺口。**KEY-03 审计发现**：Mac ClockObservation 与 Windows ClockTracker 语义完全吻合（tolerance 2s 相同、sessionBoundary==B04 重启规则）；Mac unsignedCaptureContext 的位置与 C01 审计发现精确一致（v2 候选签署 Mac 暂存未签的内容）。

### 第四组 LiDAR 校准工具（IS18-21 收口）
三模式独立统计（raycast/scene_depth/smoothed）：bias/RMSE/重复性/robust-sigma/异常值**检出并报告绝不静默丢弃**（含退化 MAD 诚实回退）/CI95 + 小样本标记；严格 CSV 导入（封闭词表、命名拒绝）；实验模板即 schema；自动报告含诚实节。**合成数据只证数学，零设备精度声明**。

### 第五组 完整业务验收（IS22-25 收口）
四个**连续业务闭环**（真实后端，连跑两遍）：巡检环（项目→缺陷→照片链→读回→报告请求，原图字节全程不变）；缺陷 B/P/A（CAS 替换：无 CAS=typed 拒绝，最终态精确 b/p2/a）；设备验收（铭牌照片→验收 issue→事件日志历史）；离线→重连→冲突→导出（排队重放=duplicate、并发 revision-1 恰一 applied + typed 冲突输者、事件日志为审计）。

### 第六组 RC6 质量收口（IS26/27 收口）
**12 份真实 PDF**（六种真实报告类型 × A4/Letter，解析器验证）+ digest sidecar（reportlab 非确定性如实处理）；ZIP V2 样例 + 篡改检测；**三马拉松对账台账**（400 行、0 重复、34 继承边、3/3 match=True、IS 命名空间隔离）。

## 实际执行测试

- Python：**1923 passed / 0 failed**（全量；IS 新增 37 项）
- Swift：**288 tests / 0 failures**（Windows 6.4.3 真实执行）
- 关键套件连跑 2 遍全稳定；OpenAPI 合同含 attest 面；升级 v1..v16

## 生产缺陷

本冲刺无新增生产缺陷（#1-#7 回归在位）。两处测试假设被真实 API 纠正：`generate_report_pdf` 位置签名 + PageSize 枚举（IS26 首版错签名）、reportlab PDF 非字节确定（digest sidecar 替代）。

## RC4 / RC5 / RC6 固定 SHA

| 线 | SHA | 状态 |
|---|---|---|
| RC4 | `01a70c3` | 冻结不变（祖先关系由对账工具复核） |
| RC5 | 定义文档 | 实验池 |
| RC6 | 定义文档 | 实验池（v2 协议候选 + attest 端点 + 校准工具；逐项晋升纪律） |

## Mac 可立即接入组件（17 个 manifest 组件）

**新增**：#15 attest 服务端 + cookbook、#16 校准统计套件、#17 Mac 集成仪表盘 + 对账台账。**升级**：WorkCamCore 288/0 含跨语言签名字节合同。入口：`MAC-INTEGRATION-DASHBOARD.md` → 按模块判定接入。

## 真机待验（Mac）

1. mac-intake 四行回报；2. KEY-03 DEVICE_PENDING 项（原位拍摄、弱网、真实 SHA-256、独立 W018、SE 生命周期、ARKit/LiDAR 实测）；3. attest 真设备流（cookbook 指引）；4. 校准 CSV 真机数据导入；5. v2 候选协议评审（Mac + 总控）。

## 已知阻塞（如实）

- Docker BLOCKED 保持（本机无 Docker Desktop；脚本级部署测试待 A16，不改宿主安全配置）
- IS09 SE↔attest 绑定候选、IS06 Mac 审查包、IS28 终验门禁重跑：依赖 Mac 协作或冲刺收口
- 剩余 IS：12 IN_PROGRESS（大多为"组件在、打包记录待"类续片）+ 2 NOT_STARTED

## 推送与备份

远端 `dev/windows-tm06` 与本地同步；bundle：`dev-windows-tm06-night1/night2` verify OK。

# WORKCAM-NIGHT-FINAL-01 · 研发报告

日期：2026-11-29 深夜 · 分支 `dev/windows-night-final-rc1`
（自 `fa36271`；本报告提交时打 `WINDOWS-PRODUCT-NIGHT-FINAL-RC1`）

## 1. 继承关系

OVERNIGHT-02（fa36271）→ 本轮；180 项 = 收口/深化/验证，历史
矩阵（120/200/150/TM-06/RC2）全数在案，本轮不重复开发。累计
生产缺陷 9 个，全部带回归。

## 2. 本轮实际源码完成

### C 队列：真实同步接线（第一阶段核心）

| 文件 | 内容 | 状态 |
|---|---|---|
| `URLSessionSyncTransport.swift` | 后端精确 wire 合同（batch/receipts/applied\|duplicate\|rejected）；**C17 差异化恢复表**：401/403/409/429(Retry-After≤300s)/5xx 各命名策略——**永不 HTTP 200 即成功** | SOURCE_IMPLEMENTED；URLSession 半边 XCODE_PENDING |
| `KeychainTokenStore.swift` | 设备级 token 凭证（rotate-on-save、clear-on-revoke） | Security 框架 XCODE_PENDING |
| ProductAssembly + WorkCamApp | **启动即接线**：endpoint→UserDefaults、token→Keychain；未配置前全离线 | 完成 |
| `SQLiteOutboxStore.swift` | OutboxStore 协议的 SQLite 持久化适配器（镜像验证过的 schema 上） | SQL 语义真文件验证；绑定 XCODE_PENDING（诚实标注在源码内） |

### G 队列：纯 Swift ZIP 核心（任务书点名要求）

**G03 达成**：`ZipWriter` 移入 WorkCamCore/WorkCamEvidence——
Foundation-only，**Windows 6.4.3 工具链真实编译+真实执行 7/7**：
- G05：CRC-32 金向量（empty/a/123456789/quick-fox）
- G02 修正钉进测试：**0x0800 = UTF-8 文件名标志**（任务书抓出
  叙事错误）；数据描述符是 0x0008，本写入器两者皆不需要
  （STORED+真实尺寸——通用接受形态）
- G06：UTF-8 文件名（中文名测试通过）
- G07：重复名/空档/超长名全部命名拒绝；确定性字节输出
- App 导出器改用**同一测试核心**（本地重复 Archive 结构删除
  ——A09 清理实例）

**WorkCamCore：295/0**（288+7 真实 Windows 执行）。

## 3. SQLite / 离线 PDF / ZIP64 状态（如实）

- SQLite：schema+迁移+事务+kill 恢复已真实文件 7/7；Swift 绑定
  XCODE_PENDING；outbox 适配器诚实标注半交付
- 离线 PDF：合成器源码完成（空项目拒绝/诚实占位）；真实字节
  需 Xcode 跑 UIGraphicsPDFRenderer
- ZIP64：**STORED 经典边界已交付并测试**；真正 EOCD64 是独立
  能力，诚实标签为后续——不把 STORED 冒充 ZIP64（G08 纪律）

## 4. 尚需 Xcode / 真机

见 WORKCAM-MAC-FINAL-ACCEPTANCE.md 层次表：XCODE_PENDING =
新源文件 9+ 与 SQLite/URLSession/Security/UIKit 绑定；
DEVICE_PENDING = 拍摄字节、App Attest 真证明、LiDAR、弱网。

## 5. 首发阻断

五项维持（Xcode 编译、拍摄字节、App Attest 真机、离线 PDF 字节、
SQLite 绑定）——其中三项本轮已把可预先验证的部分推到极限
（ZIP 格式、SQL 语义、wire 合同），Mac 腿只剩编译+硬件。

## 6. 固定 SHA / 推送 / bundle

分支顶点即候选；tag `WINDOWS-PRODUCT-NIGHT-FINAL-RC1` 随本报告
提交推送；bundle `night-final-s1` verify OK。

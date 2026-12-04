# WORKCAM-OVERNIGHT-OFFENSIVE-02 — QUEUE

## 2026-12-04 通宵全面研发攻坚 · 300 项工作池

基线：`dev/windows-overnight-offensive-02` 自 `477a6dd` 建立
（= UO-01 收口提交；其下为 a6a5d0a G04 批 → 52a8af1 RC1 tag → 2cae444 RC3 tag）
白天 UO-01 收口账面：240 项 = 172 DV / 61 SI / 6 RR / 1 soak IN_PROGRESS
Python 2172/3sk/0；Swift 556=550+6/0（in-place @ a6a5d0a）；干净克隆 540/0 @ 7a92cd0。
恢复说明已入库：`docs/DEV-ENVIRONMENT-RECOVERY.md`

## 队列（状态以 OVERNIGHT-OFFENSIVE-02-STATUS.json 为唯一权威）

A(10) 现场恢复与对账 → B(15) 相机 → C(20) 可信证据 → D(15) 离线时间 →
E(10) 定位 → F(15) 数据库 → G(20) 同步 → H(15) 标注衍生图 →
I(15) 巡检整改 → J(20) LiDAR → K(15) 三维点云 → L(15) 工业OCR →
M(10) 照片对齐 → N(20) PDF报告 → O(15) ZIP64交付 → P(20) 产品UI →
Q(15) 极限性能 → R(10) 商业化 → S(10) 安全审计 → T(15) 终局交付

## 今晚真开发焦点（扫描后确认的 Windows 可做缺口）

1. **O04：Swift 侧 >65535 条目 ZIP 测试**（Python 有 70000 条目测试，Swift 侧缺——真实缺口）
2. **D08：1h/24h/7d/30d 误差模型的明确表回归**（TimeEstimate growth 的表格式 pin）
3. **C17：RFC3161 时间戳响应解析器候选**（实验隔离：纯解析 + 验证，不做网络）
4. **I07 消费端：IssueList 界面显示 assignee/due**（G11 数据链已通，界面展示缺）
5. **K03：Swift 体素降采样**（查证 techlab Python 有、Swift 包内是否缺）
6. **Q14/Q15：150 分钟 soak 在跑**（0:30 左右落盘）
7. 其余批次按证据回写继承，逐项核对后不重复开发

## 纪律（继承全部历史红线）

冻结 tag 不动；真实缺陷立即修+回归；磁盘封顶（soak <40MB/轮自清理）；
分批提交推送 + bundle；Apple 层 XCODE_PENDING/DEVICE_PENDING/ACCOUNT_PENDING；
soak/HTTP/PDF 产物须独立读取器验证；测试数字不等于产品完成率。

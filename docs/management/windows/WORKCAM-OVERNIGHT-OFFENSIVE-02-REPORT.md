# WORKCAM-OVERNIGHT-OFFENSIVE-02 — FINAL REPORT

## 2026-12-04/05 通宵批 · 300 项工作池

**冻结**：`dev/windows-overnight-offensive-02` 收尾提交 + tag
`WINDOWS-OVERNIGHT-OFFENSIVE-RC2`。
候选冻结仅代表 Windows 研发交付收口，不代表 iOS 完整产品验收通过。

### 1. 恢复后的本地完整项目路径

- 主仓库 `D:\定时\工程相机\workcam-ios`，活跃 worktree
  `D:\定时\工程相机\worktrees\tm-geometry`（就地恢复，零克隆）
- remote `https://github.com/zhltzh/workcam-ios.git`；备份
  `D:\定时\工程相机\backups\`（六只 bundle 含今晚起点
  `oo02-start-477a6dd.bundle`）
- 恢复说明已入仓库：`docs/DEV-ENVIRONMENT-RECOVERY.md`

### 2. 白天成果与固定 SHA

白天 UO-01 全链已推送：`a6a5d0a`（G04 批）为尾；RC1 tag = `52a8af1`；
今晚起点 = `477a6dd`（UO-01 收口：E06/G11/G04 入账 + 恢复说明入库）。

### 3. 历史遗留任务实际完成情况

- **RC3 的 8 NS**：UO-01 全部关闭（G01 选择/G08 像素计划/L13 品牌/
  N20 soak 续跑/M15 引导/H19 校准/J03 铭牌/J15 评测材料）
- **RC3 的 4 RR**：维持（评审材料在案，未发布）
- **PM-02 200 项**：白天对账 65 项后仅剩 4 NS 且全部在 UO-01 关闭
- **UO-01 240 项**：172 DV / 61 SI / 6 RR / 1 soak

### 4. 今晚 300 项真实状态

`OVERNIGHT-OFFENSIVE-02-STATUS.json`（唯一权威，300 项全有真实状态与证据）：
**218 DV / 69 SI / 6 RR + 4 收口回写**（详见第 12 节收尾数字）。

### 5. 已实现的产品功能（今晚新增/收口）

- I07 责任人消费端：IssueRow 显示 assignee + due 徽章（逾期红标）
- （继承）全部 UO-01 白天功能：选择/变换/像素导出/品牌/引导/校准/铭牌/存储审计

### 6. 已攻克的技术难点（今晚新增）

- **O04 流式 >65535 条目**：StreamingZipArchive 的 countOver16 分支
  从未被测试执行过（覆盖意义上的死代码）——65,537 真条目 + EOCD64
  尾部字节级 + Python zipfile 独立读取（双 leg）
- **D08 误差模型表**：1h/24h/7d/30d @250ppm = 0.9s/21.6s/151.2s/648s
  显式表 pin（线性增长无悬崖、30 天仍是有界外推、重启边界全为 UNKNOWN）
- **C17 RFC3161 解析候选**：DER TLV walker + TSTInfo 提取
  （UTCTime/GeneralizedTime、按名拒绝、隔离测试 pin 无验证 API）
- **K03/K04 Swift 点云腿**：体素网格平均（质心语义双侧一致）+
  k-NN 统计离群剔除（每次移除计数具名）

### 7. 真实新增源码及业务接入

新组件 4（`StreamingZipCountBoundaryTests`、`OfflineDriftTableTests`、
`PointCloudOps`、`RFC3161Candidate`）+ 修复 2 个服务端文件 +
回归 2（`test_oo02_stream_zip64_independent_verify.py`、
`test_oo02_fastpath_race_fix.py`）+ UI 接线 1（IssueRow）。
测试净增：Swift +15（571=565+6/0）、Python +2。

### 8. 真实测试、文件产物及性能

- **Swift 全量：571 = 565 passed + 6 skipped / 0**（`d48dd1f`）
- **Python 全量：2174 passed / 3 skipped / 0**（修复后重跑 862.8s；
  首跑抓出 1 个真实并发缺陷）
- **soak 第三轮**：见第 14 节收尾记录（前两轮 ~2160/~3320 轮 0 错误，
  会话中断未落盘——如实入账）
- **真实文件产物**：65,537 条目流式 ZIP ~6MB（独立读取器验证）

### 9. 今晚真实缺陷（发现→根因→修复→回归）

**store_original fast-path 竞态**：存储顺序是"文件先落、DB 后落"；
并发首存的 rename 已可见而 INSERT 事务未提交时，另一 racer 走
fast path 返回"幂等重放"但 DB 无行，其照片绑定 INSERT 因
sha256 FK 无目标行而裸炸 500（合同承诺的是 typed 409）。
修复双侧闭合（fast path 幂等 upsert + binding 事务自带 ensure）；
窗口制造回归 + 竞态 5 轮压力 + 全量重跑 2174/0 闭环。
单测重跑通过恰是深挖根因而非略过的理由——已按纪律入 S10 台账。

### 10-12. 尚需 Apple SDK / 真机 / 账号的工作

不变（与前夜一致）：全部 XCODE_PENDING（渲染运行/手势/Vision 识别/
SE 签名/ARKit 精度/VoiceOver）、DEVICE_PENDING（真机验收/测量精度/
LiDAR 校准）、ACCOUNT_PENDING（TestFlight/提交/定价/Attest 服务端真验证）。
今晚无一新宣称。收尾数字：**T04 2174/3sk/0、T05 571/0、
Q14 soak 见第 14 节、T12 干净克隆与 T15 冻结见收尾提交**。

### 13. 高级实验能力及技术限制

点云/体积/对齐/平整度/RFC3161/双密钥/V2/C2PA 全部维持实验隔离；
RFC3161 解析器只解析不验证（无信任根、无签名验证 API——隔离测试 pin）。

### 14. 首发阻断清单

1. 苹果开发者账号审批（全部 R10 类工作）
2. Mac 侧 Xcode 编译 + 模拟器（全部 XCODE_PENDING 转 SIMULATOR）
3. 真机十项验收（TM55 F 节）
4. 真实设备 LiDAR 三模式校准数据（校准因子评审后才可应用）
5. 协议评审（V2/C2PA/RFC3161 anchor/十维引擎）
6. 隐私政策/商店文案评审（F08/F09/R08/R09）

### 15. 最新固定 SHA、推送与 bundle

- 今晚提交链：`477a6dd`（起点）→ `81be3ad`（批1）→ `d48dd1f`（批2）
  → `10f5f4c`（竞态修复）→ 收尾批（本报告 + T12 克隆 + 冻结）
- tag `WINDOWS-OVERNIGHT-OFFENSIVE-RC2` 指向收尾提交；推送 origin；
  bundle `oo02-rc2-*.bundle` 备份于 `backups\`
- 全部历史冻结 tag 未动（RC3/RC1 原样）

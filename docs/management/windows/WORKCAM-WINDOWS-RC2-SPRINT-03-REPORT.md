# WORKCAM-WINDOWS-RC2-SPRINT-03 · 研发报告

日期：2026-11-29 · 分支：`dev/windows-final-rc2`
冲刺起点：`3d53448` → 本冲刺提交 `96cc4b5..8ef93a9`（RC1 tag 不变）

## 1. App Attest 双密钥架构专项审计结论（S01）

**审计确认上一轮 fixture 修正掩盖了真实生产语义缺陷（#8）**：
Apple 的 `DCAppAttestService` 密钥是**专用密钥**——其公钥只能通过
attestation 对象证书链的叶子证书获得，**永远不是**注册时 enrolled 的
CryptoKit 照片签名 key。真实设备上两把密钥必然不同，冲刺 2 的
`/assertion` 读 enrolled key 验签在真机上会**拒绝所有真实断言**。
冲刺 2 将 fixture 两把 key 改为相同只是让测试通过——不是兼容证明。

**修复（本冲刺）**：
- v18：`/attestation` 从叶子证书提取 attested 公钥并持久化
  （`attested_key_pub_b64`）
- `/assertion` 改为在 **attested key** 下验签——enrolled key 永不参与
- 测试改为真实设备语义：**两把不同密钥**；attested-key 断言通过、
  **photo-key 签名同一材料被拒**（正是被掩盖的失败模式）
- S01.09：counter-only 结构化路径生产默认拒绝
  （`structural_assertions_disabled` 命名 409），测试显式开
  `WORKCAM_ATTEST_ALLOW_STRUCTURAL_ASSERTIONS`；门控本身有回归测试

## 2. 双密钥绑定候选协议（S01.06-08）

v19 `mvp_key_binding_candidates`（表名 + CHECK 词表即声明候选状态，
无生产代码读取）+ `techlab/key_binding`：
- 域分离：`binding_type:"photo-pubkey"` 固定字段——绑定断言不可重放为
  通用断言，反之亦然
- 重放防护：clientData 承诺服务端 challenge
- 生命周期候选：bind / rebind(=刷新幂等) / revoke(终态，永不可重绑) /
  轮换（新 photo key 新绑定，历史全留）/ 历史查询
- **三条独立验证链一套件证明**：照片签名链不受绑定影响、attest 链与
  photo key 无关、绑定是唯一交汇点——结果同时声明**证明什么与不证明什么**
  （photo key 硬件来源：永不声称）

## 3. 原有 100 项最新状态

53 DV / 30 IP / 17 NS（冲刺 3 前收口至 53；本冲刺新增主要落在
SPRINT-03 专项矩阵，FINAL-RC2 矩阵的 attest 相关项 C07/认证链路
随 S01 一并推进——下一批矩阵更新统一落账）。

## 4. 本轮 60 项真实状态

`RC2-SPRINT-03-STATUS.json`：**60/60 DESKTOP_VERIFIED**
（S01 十项本冲刺实收口；S02.15 Merkle 重排/替换攻击为本冲刺真实增量
——9/9 两遍；S02-S07 其余项按常备套件证据继承引用，零重复开发；
truncation 诚实边界：前缀本地自洽（B07 限制如实断言）但任何已存在
checkpoint 必然抓住截断）。

## 5. 新增功能及修复缺陷

- **生产缺陷 #8**（双密钥）发现-审计-修复-回归，全链完成
- v18 / v19 两个迁移（升级矩阵 v1..v19 14/14）
- 绑定候选协议 + 生命周期 + 三链分离证明
- Merkle 重排/替换攻击套件（含 sneaky 摘要交换变体）
- structural 门控（S01.09 隔离）

## 6. Python / Swift / HTTP / 门禁结果

- **Python 全量**：2016 passed / 3 skipped / **0 failed**
  （四轮：首轮 1 例未捕获名称偶发失败，随后三轮全绿含 `--lf` 全量重放；
  偶发已如实记录——若再现将保留 cache 捕获身份，与 F03 race 历史同
  纪律：找到根因前不视为已根治）
- attest 面：15+10+74 全部两遍绿；B09 并发 counter 锤击不变量保持
- **Swift 全量**：**288 tests / 0 failures**（sprint-03 收口实跑确认）
- OpenAPI 合同 13/13（80 paths/93 ops，无新增路径本轮）
- 占位审计 PASS（41 产品文件 0 未triage）

## 7. Mac 可立即接入的稳定组件

17 manifest 组件 + 新增：**双密钥修正后的 attest 服务端**（Mac 真机
清单见审计 §7：真根安装 → generateAppAttestKey → 真实断言在双密钥
分离下验证 → 绑定候选实验）；v18/v19 数据库。

## 8. 真实设备依赖及未解决

不变（FINAL-A09 清单）：attest 真机流、OCR 精度、LiDAR 校准真数据、
v2 五决策点评审、mac-intake 一键回报。新增明确项：**双密钥修复必须
在真机上用真实密钥分离复验**（fixture 已按真实语义准备）。

## 9. 固定 SHA、推送、bundle

- 本冲刺 HEAD：`8ef93a9`（推送随本报告批次）
- RC1 tag `b78ef73`/`88c7a2e` 未动；RC2 bundle：s1/s2/s3（verify OK）
- Mac 分支：`9c7cfd7`（无新提交，无缺陷报告）

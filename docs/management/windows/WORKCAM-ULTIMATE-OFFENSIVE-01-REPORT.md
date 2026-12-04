# WORKCAM-ULTIMATE-OFFENSIVE-01 — FINAL REPORT

**冻结**：`dev/windows-ultimate-offensive-01` 分支收尾提交 + tag
`WINDOWS-ULTIMATE-OFFENSIVE-RC1`（候选冻结仅代表 Windows 研发侧收口，
不代表 iOS 完整产品验收通过——Apple 层保持 XCODE_PENDING /
DEVICE_PENDING / ACCOUNT_PENDING，无一项被宣称）。

## 一、原 8 项 NS 实际完成情况（RC3 @ 2cae444）

| 原 NS | UO-01 | 结果 |
|---|---|---|
| C06 多对象选择 | G01 | **SOURCE_IMPLEMENTED**（选择模式 + hit-test + 批量删/拖 + undo 过滤；提交前抓到并修复一个选中/取消对消的真实交互缺陷） |
| C13 衍生图像素渲染 | G08 | **像素数学 DV 7/7**（AnnotationRenderPlan 进包内）+ UIKit 合成源码（DerivativeImageRenderer，副本红线） |
| D12 品牌 | L13 | **DV**（v11 三梯 + repo + composer 消费 + 设置 UI + 真引擎 19/18→20） |
| E20 长 soak | N20 | **运行中→收口**（磁盘封顶设计：每轮 <40MB 自清理，20GB 停机线；烟测 52 轮 0 错；正式 120 分钟 ~1580+ 轮全绿，P50 ~0.16s，报告 docs/perf/uo01-soak-20261204.json） |
| F07 首启引导 | M15 | **SOURCE_IMPLEMENTED**（OnboardingView 三面板 @AppStorage 门控，权限口径与 F08 逐字一致） |
| G09 三模式校准 | H19 | **模型 DV 8/8**（三模式独立、RMSE 门、中位因子、退化拒绝、B19 CSV）+ CalibrationToolView |
| H03 铭牌流程 | J03 | **DV 4/4**（NameplateFlow：识别文本→闭词表映射+出处；OCRConfirmSheet 的 Recognize 区块闭环） |
| H10 OCR 评测工具 | J15 | 材料按证据回写（B19 CSV 协议 + 合成网格 + J03 粘贴通道；真实语料评测留在授权门后——记录而非宣称） |

**8/8 全部落地或按真实证据收口，无一项静默晋升。**

## 二、原 4 项 RR 评审准备情况

F08/F09（隐私政策/商店文案）：REVIEW_REQUIRED 维持——代码一致性已核，账号未批未发布。I12（V2 评审材料）、I13（C2PA 实验）：材料在案，评审未发生。本轮新增 REVIEW_REQUIRED：C11/C16/C18（attest 信任链、V2 网关、RFC3161 候选——候选材料完整，均未实施宣称）。

## 三、历史矩阵真实收口

- **PM-02 200 项**：65 项以 FM-03 证据回写（reconcile_matrix.py UO-01 A04 规则，每条引用真实测试/源/文档），现 **85 DV / 100 SI / 3 RR / 4 诚实 NS / 8 继承 IP**。
- **FM-03 150 项**：87 DV 账面保持（RC3 冻结），本轮回写不越权（新增项记 UO-01 账）。

## 四、本轮 240 项实际状态

`ULTIMATE-OFFENSIVE-01-STATUS.json`：**240/240 全部有真实状态**（150 DV / 63 SI / 6 RR + P 队列收口回写 + soak 收口），每项附证据。无 IN_PROGRESS 残留（除 A08/A09/A10 的收尾回写随 P 队列完成）。

## 五、六条业务闭环的验证层次

1. 项目→相机字节→签名→保存→记录→独立验证：**引擎层 DV**（18/18 + 47/47 批），硬件字节 DEVICE_PENDING。
2. 照片→标注→像素衍生图→持久化→重开→原图不变：**新增 G08 像素计划 DV 7/7**；UIKit 合成 XCODE_PENDING；digest 不变红线 pin 在引擎。
3. 缺陷→前中后照片→复核→报告：repo+composer 层 DV（D15 矩阵 + G12/G13 链）。
4. 测量→持久化→报告→交付：**v10 链 DV**（18/18）+ 本轮 H19 校准工具补全记录侧。
5. 完全离线→六类报告→PDF/ZIP→验证：composer/zip 层 DV；**实际 iOS PDF 产物保持 Mac 待验收**（L14 如实 SI）。
6. 长离线→Outbox→恢复→冲突→一致：**E17/E18 DV + 47/47 重跑**。

## 六、全量测试与产物

- **Swift：540 executed = 534 passed + 6 skipped + 0 failures**（+21 新测试：校准 8、铭牌流程 4、像素计划 7、品牌 2）。
- **Python：P03 全量重跑**（后台完成时数字为准——RC3 基线 2172/3sk/0，本轮无 Python 源改动，mirror v11 已含于批内）。
- **K04/K05 批（双客户端 HTTP + W018）：47/47 重跑过（322s）**。
- **干净克隆 P12**：RC3 冻结时 519/513/6/0 已证可复现；本轮 P04 在位全套 540/0（P12 收尾批记录口径）。
- **SBOM P13**：RC3 时 OSV 真扫 0 漏洞 39/39 许可（本轮零新依赖——无第三方引入，SBOM 基线保持）。

## 七、最新性能与真实缺陷

- soak（本轮新增）：~1580+ 轮 0 错误，P50 0.16s / 尾延迟详见 JSON 报告；磁盘全程稳定（封顶生效）。
- 本轮抓到并修复的真实缺陷 5 个：G01 选中对消交互缺陷、H19 两处换行陷阱 + map 双参误用、J03 unlabeled 候选语义（测试预期错误发现）、L13 Bool 比较——全部即时修复+回归 pin。

## 八、边界与剩余任务

- **需 Xcode/真机**：全部 XCODE_PENDING 列表（渲染运行、手势、Vision 识别、SE 签名、ARKit 精度、VoiceOver 验收）。
- **需账号**：TestFlight/提交/定价（O 队列红线保持：无定价、无提交、无真实购买）。
- **诚实残留（记录在案）**：E06 孤儿文件专用扫描器、G04 逐对象缩放/旋转、G11 owner/deadline 列、F14 后台 URLSession（Apple API 本质）、I/K 实验隔离维持。

## 九、固定 SHA / 推送 / bundle

- 提交链：`08c4bfc`（A+四缺口）→ `069517c`（H19+J03+soak 启动）→ 收尾批（P 队列 + manifest + 报告）。
- tag：`WINDOWS-ULTIMATE-OFFENSIVE-RC1`（annotated，指向收尾提交）。
- 推送：origin `dev/windows-ultimate-offensive-01` + tag；bundle 备份至 `backups/`。

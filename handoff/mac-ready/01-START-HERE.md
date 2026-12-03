# Mac Ready · FINAL-MARATHON-03 候选（RC3 冻结前置交付）

**候选固定版本**：`dev/windows-final-marathon-03` @ `77480b9`
（基线：RC2 冻结 `9c53374` + tag `WINDOWS-TECHNICAL-BREAKTHROUGH-RC2`；FM-03 增量 5 笔提交）
机器可读清单：`handoff/mac-ready/integration-manifest.json`（22 组件，每项含路径/依赖/验证状态/接入方式/限制）
状态矩阵：`docs/management/windows/PRODUCT-MARATHON-02-STATUS.json`（A04 对账后 56 DV / 67 SI / 69 NS）

## 与上一份候选的本质区别

**WorkCamCore 已在 Windows 真实编译并全绿**：Swift 6.4.3 工具链（MSVC x86_64），
`swift build` + `swift test` 486/486 通过（含真实 SQLite 引擎测试、真 341+ 组件用例）。
历史文档中「Swift 未在 Windows 编译、4 次工具链安装失败」的记录已作废。
Mac 侧仍需 Xcode/Apple SDK 编译：SwiftUI 参考层、UIKit 渲染链、Secure Enclave、ARKit（`#if canImport(SwiftUI)` 门控内）。

## Mac 接入顺序（按依赖）

1. **克隆**：`git clone --branch dev/windows-final-marathon-03 <repo>`，`cd backend`
2. **后端起服务**：`bash bootstrap.sh`（macOS bootstrap，跑一次回报即可）→
   `python scripts/db_admin.py init` → `uvicorn app.main:app`
3. **验证合同**：`python scripts/win_hotfix_live.py .`（真 HTTP 全链）
4. **Swift 包**：`swift test --package-path ../swift/WorkCamCore`
   （黄金向量资源已在包内；版本不符即 FAIL。Windows 已跑通 486/486，Mac 对 Apple SDK 复跑应同样全绿）
5. **一键整链**：`bash handoff/mac-ready/mac-product-intake.sh`
   （7 步：preconditions → 包解析 → Debug → Release → swift test → pytest → XCUITest）
6. **十项真机验收**：`docs/mac/TM55-HANDOFF.md` 第 F 节

## 22 组件一览（要点）

| # | 组件 | 状态 |
|---|---|---|
| 01 | EXIF 1..8 + 极端布局黄金向量 | DESKTOP_VERIFIED |
| 02 | 工程模板 + 检查清单 + 动态表单 | DESKTOP_VERIFIED |
| 03 | WorkCamCore Swift 包 | **DESKTOP_VERIFIED（Windows 真实编译 486/0）**；Apple SDK 层 XCODE_PENDING |
| 04–07 | 流式 ZIP64 / 六类报告模型 / evpack V2 / 网页验证器 | DESKTOP_VERIFIED |
| 08–09 | API 契约 / 双向同步协议 | DESKTOP_VERIFIED |
| 10 | 时间与定位组件 | DESKTOP_VERIFIED（数值对拍 1.015 一致） |
| 11 | 工程测量算法 | DESKTOP_VERIFIED |
| 12 | 真机验收清单 | DEVICE_PENDING（Mac 执行） |
| 13–17 | OCR 样本合同 / 配准 PoC / Attest 服务 / 校准统计 / Mac Dashboard | 各自如实 |
| **18** | **标注编辑器真实持久化（v8 schema）** | **DESKTOP_VERIFIED（17/17 真引擎往返；原图摘要 UNTOUCHED 红线）** |
| **19** | **六类报告真实数据绑定（composer）** | **DESKTOP_VERIFIED（7/7；每类报告取自己的字段）** |
| **20** | **三个深度检测器 + 组合门** | **DESKTOP_VERIFIED（4/4；被拒行永不进测量主张）** |
| **21** | **1 万照片索引/深分页/组合筛选压测（真引擎）** | **DESKTOP_VERIFIED（单事务写 106ms / 深页 0.18ms / 筛选 4.6ms）** |
| **22** | **英文隐私政策 + App Store 文案候选** | **REVIEW_REQUIRED（代码一致性已核；账号未批不提交）** |

## 诚实边界（本候选永不越线）

- Windows 编译是 MSVC x86_64 + FoundationNetworking；Apple 专属层（SwiftUI/UIKit/SE/ARKit）在 Mac 编译前一律 XCODE_PENDING
- 43 个 app 侧 Swift 文件已全部通过 `swiftc -parse` 语法审计；但这不等于 Xcode 构建通过
- 十维引擎是隔离候选，未经评审不接生产 verify 路由
- 全部 device 项未宣称；App Attest 合成向量 ≠ Apple 材料；深度检测器/性能数字均出自桌面环境，不冒充 iPhone 结果
- 推理时间非认证拍摄时间；GNSS 非不可伪造证明
- 账号未批：不提交审核、不定价、不宣称 TestFlight

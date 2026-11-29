# WORKCAM-PRODUCT-OVERNIGHT-01 · 研发报告

日期：2026-11-29 深夜 · 分支：`dev/windows-product-rc1`（自产品线
`8a26ea0` 起，单会话连续推进至本报告提交）

## 0. 开场对账（任务书要求的核对）

- HEAD、分支、8 个新文件、pbxproj 52 处引用：全部与上批报告一致
- **A04 核出真实缺口并当场修复**：AppShell 此前只是源码存在——
  正式入口 `WorkCamApp` 仍启动旧 `ContentView`。本夜第一批把它
  接上（.prototype 枚举保留原路径 = A06 安全回退）
- MAIN-DEVELOPMENT-01 维持"不存在、不虚构"的记录；其职责要求
  已融入本 120 项矩阵

## 1. 原 150 项产品矩阵状态

PRODUCT-MARATHON-01 矩阵在案：A/B 队列由本夜收口（A01-A10 实
审计 + B 架构/相机/项目全部推进）；C..M 由本夜 120 项矩阵逐项
对应落实，零重复开发。

## 2. 本轮 120 项真实状态

**56 SOURCE_IMPLEMENTED / 59 IN_PROGRESS / 5 XCODE_PENDING**
（SOURCE_IMPLEMENTED = 产品源码已写并挂载；XCUITest/Previews =
XCODE_PENDING——Mac 编译执行；无一项虚报为"已验收"）

### 核心链路已通（本轮最大成果）

**打开 App → 选项目 → 拍摄 → 可信保存 → 照片网格 → 缺陷记录 →
报告请求 → 同步状态** 全部走真实组件：

| 链路环节 | 实现文件 | 调用的真实组件 |
|---|---|---|
| 入口 + DI | WorkCamApp → ProductAssembly | ServiceRegistry、OutboxEngine、注入时钟/UUID（WorkCamSync C14/B01） |
| 拍摄上下文冻结 | ProfessionalCameraView.capture() | CaptureContext.validateForSigning（288 套件） |
| 原子保存+签名 | CaptureSavePipeline | AtomicFile.sha256Hex（FIPS 钉定）、PhotoSigningKeyManager（SE P256） |
| 记录+离线队列 | CaptureCoordinator | PhotoRecord、OutboxOperation（真实 wire 词表） |
| 位置选择 | CaptureDestinationSheet | LocationPath（11 测试组件） |
| 照片网格 | ProjectDetailView | 摘要寻址存储读取 |
| 缺陷创建 | DefectCreateView | outbox issue_create（离线优先） |
| 测量 | MeasurementView | distance3D/fitPlaneLeastSquares/polygonArea3D/angleBetweenVectors（288 套件真 API） |
| 可信展示 | TrustStatusView | AttestationDisplay 词表（七声明分离） |
| 同步状态 | SyncStatusView | OutboxEngine.pendingCount（本夜新增 public API） |
| 报告 | ReportHomeView | 六类型引擎词表 + PDFKit 容器 |

## 3. 新增 Apple API 源码（全部 Windows 编写）

AVFoundation（会话/中断/对焦/变焦）、Secure Enclave +
Keychain（CryptoKit/Security）、DeviceCheck App Attest 客户端
（含 nonce 公式 + 双密钥纪律）、ARKit 容器、PDFKit 预览、
XCUITest 四条流——均按任务书要求诚实标注 XCODE_PENDING /
DEVICE_PENDING。

## 4. 实际测试

- **WorkCamCore：288/0**（本夜新增 pendingCount 后重验）
- 后端 2145/0 为基线；全量回归在收口批执行
- XCUITest：源码 + a11y id 就绪（Xcode STEP 7 执行）

## 5. 新发现/修复的真实缺陷

本夜无新增产品缺陷；A04 入口缺口是最大发现（已修）。历史 8 个
生产缺陷回归全部在案。

## 6. Mac 一键验收

`bash handoff/mac-ready/mac-product-intake.sh`（7 步前置检查；
永不卸载/清数据/签名）。完整设备步骤见
`WORKCAM-MAC-MORNING-ACCEPTANCE.md`。

## 7. 首发阻断项（诚实）

1. Xcode 编译尚未发生（全部新文件为 XCODE_PENDING）
2. 拍摄字节源（AVCapturePhotoOutput delegate）需真机调试
3. App Attest 真机流需配置真实 Apple root
4. 离线 PDF 渲染器未内置（UI 已如实说明）
5. AppState SQLite 持久化为 Mac 集成步骤

## 8. 固定 SHA / 推送 / bundle

随本报告提交后：分支顶点即候选；推送后打
`WINDOWS-PRODUCT-OVERNIGHT-RC1` tag；bundle 备份 s2 验证。

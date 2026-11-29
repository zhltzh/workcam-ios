# WORKCAM-MAC-MORNING-ACCEPTANCE

Windows 通宵产品研发（PRODUCT-OVERNIGHT-01）完成后的 Mac 最小验收清单。
候选分支：`dev/windows-product-rc1` · RC1 冻结 `88c7a2e` 未动。

## 一键命令

```bash
git fetch && git switch dev/windows-product-rc1
bash handoff/mac-ready/mac-product-intake.sh
```

七行 STEP-1..7 PASS/FAIL 就是全部验收回报。前置条件自动检查；
不会卸载 App、不会清数据、不会签名。

## 期望结果

| Step | 内容 | 期望 |
|---|---|---|
| 1 | 环境前置 | PASS |
| 2 | 解析 swift/WorkCamCore 本地包 | PASS（6 产品依赖） |
| 3 | Debug 构建（WorkCam 目标，模拟器 destination） | PASS（未签名） |
| 4 | Release 构建 | PASS（未签名） |
| 5 | `swift test --package-path swift/WorkCamCore` | **288 tests / 0 failures** |
| 6 | 后端全量 pytest | **2145 passed / 0 failed** |
| 7 | XCUITest（WorkCam-Workflow scheme，iPhone 17 Pro Max 模拟器） | 4 条产品流 |

## 新增产品源码（15 个文件，全部已挂 pbxproj）

App 入口与架构：`WorkCamApp`（真实入口，.prototype 保留原型回退）
ProductAssembly / AppState / AppShell / CaptureCoordinator /
FeatureFlags
相机与拍摄链：CameraSessionController / ProfessionalCameraView /
CaptureDestinationSheet / CaptureSavePipeline
安全：PhotoSigningKeyManager / AppAttestClient / TrustStatusView
业务界面：ProjectsListView / ProjectDetailView / DefectCreateView /
MeasurementView / ReportHomeView
UI 测试：WorkCamProductFlowsUITests（Tests/UI/，已挂
WorkCamUITests 目标）

## 真机待验清单（Windows 无法执行，状态如实）

1. **构建**：Xcode 对 15 个新文件的编译（XCODE_PENDING——Windows
   无法编译 iOS 目标；WorkCamCore 288/0 已在 Windows 工具链验证）
2. **相机硬件流**：AVFoundation 预览 + 拍摄字节到 pipeline
   （DEVICE_PENDING——模拟器 SE/相机均不可用）
3. **Secure Enclave**：真机创建密钥 + 签名（模拟器 = 诚实
   unavailable，产品代码已按此设计）
4. **App Attest**：DCAppAttestService 真机流（客户端源码 + 服务端
   全逻辑均已就绪；需配置 `WORKCAM_ATTEST_ROOT_PEM`）
5. **ARKit 测量**：真机 raycast/depth 喂数给 MeasurementView
6. **XCUITest 全绿** + 每个主要页面截图（视觉验收）

## 已知限制（诚实清单）

- 照片字节传递（AVCapturePhotoOutput delegate → pipeline）标注
  DEVICE_PENDING：capture() 已接通完整事务，字节源待真机调试
- 离线 PDF 渲染器未内置（报告生成当前走后端引擎队列——UI 已如实
  说明，无占位 PDF）
- AppState 持久化当前为内存（SQLite 适配器是 Mac 集成步骤；模型即
  WorkCamCore 的，无并行数据源）
- 归档列表、照片详情 sheet、标注画布等 UI 属下一批次（已列入矩阵
  IN_PROGRESS，不虚报）

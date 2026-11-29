# WORKCAM-MAC-FINAL-ACCEPTANCE

NIGHT-FINAL-01 交付后的 Mac 最终验收清单。
候选分支：`dev/windows-night-final-rc1`（自 `fa36271`）· 全部历史
冻结 tag 未动。

## 一键命令

```bash
git fetch && git switch dev/windows-night-final-rc1
bash handoff/mac-ready/mac-product-intake.sh
```

七行 STEP PASS/FAIL 即全部回报。前置条件自动检查；不卸载、
不清数据、不签名。

## 期望结果

| Step | 期望 |
|---|---|
| 1 环境 | PASS |
| 2 解析 WorkCamCore 本地包（6 产品依赖） | PASS |
| 3 Debug 构建（新挂的 9+ 个产品文件） | PASS（未签名） |
| 4 Release 构建 | PASS（未签名） |
| 5 `swift test`（WorkCamCore） | **295 tests / 0 failures**（含 ZipWriter 7） |
| 6 后端全量 pytest | **2152+ passed / 0 failed** |
| 7 XCUITest（4 条产品流） | 按输出 |

## 本候选的验证层次（状态纪律）

| 层 | 已真实验证 | 待 Xcode | 待真机 |
|---|---|---|---|
| WorkCamCore 包 | **295/0 Windows 实跑**（ZipWriter CRC 金向量/布局/UTF-8/守卫；标注 9 类词表；Outbox/冲突/恢复全套） | — | — |
| SQLite 层 | schema+迁移+原子性+kill 恢复 **真实文件 7/7**（含 Swift↔Python 漂移检查） | LocalDatabase/SQLiteOutboxStore 编译绑定 | WAL 行为 |
| ZIP 产物 | 纯 Swift 写入器 **Windows 实跑 7/7** + Python 孪生真实 zipfile 读取 2/2 | 导出器 UIKit 半边 | 大档案实机 |
| 离线 PDF | 合成器源码 + 空项目拒绝 + 诚实占位 | UIGraphicsPDFRenderer | 实际 PDF 字节 |
| 同步传输 | wire 合同对齐 2145 测后端；401/403/409/429/5xx 命名路由 | URLSession/Security 框架 | 弱网/后台 |
| 拍摄链 | 身份台账/背压/HEIF/EXIF 源码纪律 | AVFoundation | 真实字节 |
| App Attest | 客户端+服务端全逻辑（合成证明）；NOT_ATTESTED 词表 | DeviceCheck | 真实证明 |

## 首发阻断（当前如实清单）

1. **Xcode 编译**：全部新源文件 XCODE_PENDING（Mac 一条命令）
2. **拍摄字节**：AVPhotoProvider 输出 delegate 真机联调
3. **App Attest**：真实 Apple root + 真机流（服务端已就绪）
4. **离线 PDF**：合成器需 Xcode 跑出真实字节
5. **SQLite 绑定**：适配器 SQL 语义已验证，绑定需 Xcode 编译

## 最少用户操作

1. 跑 intake 回报七行
2. Xcode 打开工程确认包解析 + 两配置构建
3. 真机装 Debug 版过四条 XCUITest 流
4. 每页截图回传（视觉验收）

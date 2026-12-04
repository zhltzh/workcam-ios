# WorkCam 开发环境恢复说明

> 用途：重装开发工具或换机后快速恢复研发现场。本文件随仓库提交，
> 最新版本永远在 dev 分支上。

## 仓库位置

| 项 | 值 |
|---|---|
| 主仓库（含全部历史） | `D:\定时\工程相机\workcam-ios` |
| 活跃 worktree（日常开发） | `D:\定时\工程相机\worktrees\tm-geometry` |
| Git remote (origin) | `https://github.com/zhltzh/workcam-ios.git` |
| 备份 bundle 目录 | `D:\定时\工程相机\backups\` |

网络不可直连 GitHub 时，推送用本机代理：
`git -c http.proxy=http://127.0.0.1:10809 push origin <branch>`

## 关键分支与冻结点（按时间序）

| 分支 / tag | SHA | 含义 |
|---|---|---|
| `WINDOWS-TECHNICAL-BREAKTHROUGH-RC2` | `9c53374` | TB-02 冻结 |
| `WINDOWS-FINAL-MARATHON-RC3` | `2cae444` | FM-03 冻结（150 项账面 87 DV） |
| `dev/windows-ultimate-offensive-01` | `a6a5d0a` | UO-01 白天全天（240 项 + E06/G11/G04 收口） |
| `WINDOWS-ULTIMATE-OFFENSIVE-RC1` | `52a8af1` | UO-01 源候选冻结 |
| `dev/windows-overnight-offensive-02` | 见 `git log -1` | 当前通宵批 |

冻结 tag 一律不动（安全红线）；新工作一律在新分支上推进。

## 工具链

| 项 | 值 |
|---|---|
| Swift | 6.4.3（`swift --version` 核对） |
| 真实安装位置 | `D:\Programs\Swift`（约 4.9 GB） |
| C 盘路径 | `C:\Users\admin\AppData\Local\Programs\Swift` 是指向 D 盘的**目录联接（Junction）**——卸载器会顺着联接删掉 D 盘真实文件，**不要卸载** |
| `SDKROOT` | `C:\Users\admin\AppData\Local\Programs\Swift\Platforms\6.4.3\...\Windows.sdk\`（经联接解析到 D 盘） |
| Python venv | `backend\.venv`（仓库内自带，无需重建） |

Swift on Windows 已知坑（known_risks 全文见
`handoff/mac-ready/integration-manifest.json`）：
- CJK 路径 lld-link 失败 → 一律加 `--scratch-path D:/Temp/zhanlu/swift-scratch`
- SwiftPM 前端偶发 StackOverflow → 直接重试即可
- scratch 增量状态偶发损坏（旋转的 no-diagnosis 编译失败）→ 删 scratch 冷编

## 常用命令

```powershell
# Swift 全套（约 80 秒，556 测试）
swift test --package-path "D:\定时\工程相机\worktrees\tm-geometry\swift\WorkCamCore" --scratch-path "D:\Temp\zhanlu\swift-scratch"

# Python 全量（约 13 分钟，2172 通过）
cd D:\定时\工程相机\worktrees\tm-geometry\backend; .\.venv\Scripts\python.exe -m pytest tests -q

# 双客户端 HTTP + W018（47 项，约 5 分钟）
cd backend; .\.venv\Scripts\python.exe -m pytest tests\test_techlab\test_h10_conflict_e2e.py tests\test_techlab\test_d10_two_client_e2e.py tests\test_techlab\test_b02_w018_verifier.py -q

# 长跑 soak（磁盘封顶，G05 教训内置）
.\.venv\Scripts\python.exe tools\uo01_soak.py --minutes 150 --out docs\perf\oo02-soak-20261204.json
```

## 恢复步骤（从零）

1. `git clone https://github.com/zhltzh/workcam-ios.git D:\定时\工程相机\workcam-ios`
2. 若 GitHub 不可达 / 远端缺提交：`git fetch D:\定时\工程相机\backups\<最新>.bundle`
   （bundle 含分支 + tag，可直接 `git fetch <bundle> 'refs/heads/*:refs/heads/*'` 恢复）
3. `git worktree add D:\定时\工程相机\worktrees\tm-geometry dev/windows-overnight-offensive-02`
4. Swift 工具链按上表装到 D 盘 + 建 junction（若已装跳过）
5. backend venv 已在仓库内（若失效：`python -m venv backend\.venv` 后
   `pip install -r backend\requirements.txt`）
6. 跑上面三条测试命令核对基线

## 项目管理账本

- 任务矩阵（唯一权威状态）：`docs\management\windows\ULTIMATE-OFFENSIVE-01-STATUS.json`
  （240 项，每项含 status + evidence）与今晚的
  `docs\management\windows\OVERNIGHT-OFFENSIVE-02-STATUS.json`
- 调用图：`docs\management\windows\FINAL-MARATHON-03-CALLGRAPH.md`（含 UO-01 增补）
- mac-ready 交接：`handoff\mac-ready\`（25 组件 manifest + 七步一键脚本）

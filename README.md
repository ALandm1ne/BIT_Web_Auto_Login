# BIT_Web_Auto_Login

[![License: MITNC-1.0](https://img.shields.io/badge/License-MITNC--1.0-red.svg)](./LICENSE)

为北京理工大学（BIT）深澜校园网提供 Windows 开机自启管理脚本和脱敏配置模板。校园网认证与断线重连由 [Mmx233/BitSrunLoginGo](https://github.com/Mmx233/BitSrunLoginGo)（AGPL-3.0）完成，其主要登录逻辑源自 [coffeehat/BIT-srun-login-script](https://github.com/coffeehat/BIT-srun-login-script)。

为区分本仓库的 MITNC-1.0 与上游的 AGPL-3.0 许可，本仓库不分发 `bitsrun.exe` 或上游 Go 源码。请从上游单独下载程序。

## 功能特性

- Windows 启动时以 `SYSTEM` 身份在后台运行，无需等待用户登录桌面。
- 模板默认开启断线守护，每 60 秒检查一次网络状态，掉线后尝试重新认证。
- 双击批处理脚本即可安装、查看状态或卸载，按需请求管理员权限。
- 安装时为本目录的 `bitsrun.exe` 添加 Windows 防火墙出站允许规则。

## 快速开始

需要 Windows PowerShell 5.1 和管理员权限。请选用固定的本地目录，确保 `SYSTEM` 能读取文件，且其他普通用户无法替换程序或修改配置。

### 1. 获取仓库

下载仓库 ZIP 并解压，或使用 Git 克隆。下文命令均在仓库根目录执行。

```powershell
git clone https://github.com/ALandm1ne/BIT_Web_Auto_Login.git
Set-Location .\BIT_Web_Auto_Login
```

### 2. 下载登录程序

打开 [BitSrunLoginGo Releases](https://github.com/Mmx233/BitSrunLoginGo/releases)，选择匹配处理器架构的 Windows 版本。解压后将可执行文件命名为 `bitsrun.exe`，与 `Config.example.yaml` 放在同一目录。

### 3. 填写校园网账号

首次配置时运行以下命令。已有 `Config.yaml` 时直接编辑，避免覆盖原配置。

```powershell
Copy-Item .\Config.example.yaml .\Config.yaml
notepad.exe .\Config.yaml
```

在 `form` 下将学号填入 `username`，校园网密码填入 `password`。保留引号和空格缩进，按 UTF-8 保存。其余字段通常可沿用模板。若密码含反斜杠或双引号，可用 YAML 单引号包裹整个密码，密码中的单引号写成两个连续的单引号。

> **请保护账号信息。** `Config.yaml` 存有明文密码。只编辑本地副本，不要把凭据写进模板、提交配置或公开原始日志。`.gitignore` 无法阻止强制添加或手动打包。

### 4. 安装并确认联网

双击 `scripts\install.bat`，确认 Windows 提权提示。也可在管理员 PowerShell 中执行以下命令。

```powershell
.\scripts\install.ps1 install
```

安装后会立即请求启动任务。双击 `scripts\status.bat` 查看状态，再打开网页确认能够联网。`Running` 只说明任务正在运行，认证结果请结合实际网络和日志判断。

## 常用管理命令

在管理员 PowerShell 中按需选择一条命令。

| 操作 | 命令 | 双击快捷方式 |
| --- | --- | --- |
| 安装或更新并启动 | `.\scripts\install.ps1 install` | `scripts\install.bat` |
| 查看任务状态和上次运行结果 | `.\scripts\install.ps1 status` | `scripts\status.bat` |
| 重启并重新读取配置 | `.\scripts\install.ps1 restart` | — |
| 启动任务 | `.\scripts\install.ps1 start` | — |
| 停止本次运行，保留下次开机自启 | `.\scripts\install.ps1 stop` | — |
| 移除任务和匹配的出站规则 | `.\scripts\install.ps1 uninstall` | `scripts\uninstall.bat` |

卸载会保留程序、配置和日志。若要迁移目录，先在原目录卸载，移动文件后再安装。脚本遇到指向其他程序路径的同名任务时会停止操作。

## 工作原理与常见问题

任务计划程序在系统启动时触发 `BitSrunLogin`，以仓库根目录为工作目录运行 `bitsrun.exe --auto-acid --auto-enc`。程序从该目录读取 `Config.yaml`。守护检查间隔由 `settings.guardian.duration` 控制，单位为秒，取正整数。

**为什么默认启用自动探测？** 认证入口使用的 `acid` 和 `enc` 可能随网络环境变化。两个参数让程序自动探测这些值，一般无需手改 `meta.acid` 和 `meta.enc`。如果无法连接认证入口，先确认电脑已接入校园网，再核对 `form.domain` 是否适用于当前网络。

**缺少配置或修改了密码怎么办？** 上游程序首次运行可自动生成配置。若尚未配置北理工参数，建议从模板创建本地副本。修改 `Config.yaml` 后运行 `.\scripts\install.ps1 restart`，无需重装。

**如何查看登录日志？** 在 `Config.yaml` 的 `settings.log` 下将 `write_file` 和 `debug_level` 改为 `true`，保持 `log_path: ./`，然后重启任务。到仓库根目录查看新日志。排查后将这两项恢复为 `false` 并再次重启，分享日志前先移除账号、令牌等敏感信息。

**找不到程序或任务启动失败？** 检查文件名是否为 `bitsrun.exe` 和 `Config.yaml`，留意 Windows 隐藏的扩展名。确认目录没有移动，且 `SYSTEM` 有权读取目录并执行程序。如安装提示出站规则添加失败，请检查本机的防火墙策略。

## 目录结构

```text
BIT_Web_Auto_Login/
├── Config.example.yaml   # 脱敏模板
├── Config.yaml           # 本地配置，已忽略
├── bitsrun.exe           # 上游程序，需自行下载，已忽略
├── scripts/
│   ├── install.ps1       # 安装与管理入口
│   ├── install.bat       # 安装
│   ├── status.bat        # 查看状态
│   └── uninstall.bat     # 卸载
├── .gitignore
├── README.md
└── LICENSE
```

## 许可协议

[MITNC-1.0](./LICENSE) (`LicenseRef-MITNC-1.0`)

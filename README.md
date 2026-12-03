# deepseek-harness-multi

**Windows 下的 DeepSeek Harness 桌面端多开与环境隔离工具**

Zero-dependency PowerShell & Batch toolkit to create cleanly isolated **DeepSeek Harness (Desktop)** instances on Windows that run **side-by-side** with your primary installation — without leaking API keys, sessions, settings, or hitting Electron's single-instance lock.

![Dual-instance preview](./assets/preview.jpg)

---

## 为什么需要它？ / Why?

直接复制 `DeepSeek Harness.exe` 或只改 `DSH_HOME` 通常会踩三个坑：
1. **单实例锁冲突**：Electron 桌面壳调用了 `requestSingleInstanceLock()`，如果共用默认用户数据目录，开第二个窗口只会把焦点切回主窗口。
2. **环境变量串台**：从终端或子进程启动时，容易继承主环境的 `DSH_*` 或 `ELECTRON_RUN_AS_NODE`，导致副本误读/覆盖主环境配置。
3. **误删主程序风险**：全量复制安装目录时容易顺手把 `Uninstall DeepSeek Harness.exe` 复制过去，一旦误点会直接卸载主安装。

`deepseek-harness-multi` 通过 **三重隔离** 一次性解决上述问题：

| 隔离层级 | 机制 | 作用 |
| :--- | :--- | :--- |
| **运行时数据隔离** | 清除继承的 `DSH_*` 并显式设置 `DSH_HOME` + `DSH_PROFILE_DIR` | 独立存放凭证 (`.credentials.yaml`)、配置 (`profiles`) 和历史会话 (`sessions`) |
| **桌面壳与单实例锁隔离** | 传入独立的 `--user-data-dir` | 独立 Electron 窗口缓存与锁作用域，**支持与主环境真正同时运行** |
| **程序目录隔离（可选）** | `Shared` 轻量共享 / `Copy` 完整复制（`robocopy` 自动排除卸载程序） | 按需选择省硬盘还是彻底独立副本 |

> **端口说明**：DeepSeek Harness 桌面壳启动本地 Host 时默认使用 `--port 0`，由操作系统动态分配空闲端口，因此主环境与多个副本可以同时运行而不会发生端口冲突。

---

## 快速开始 / Quick Start

### 方式一：双击交互向导（最简单）
1. 下载或 Clone 本仓库。
2. 双击运行 **`Start-Wizard.bat`**。
3. 输入实例名称（如 `work`、`test`），选择模式（`Shared` 轻量 / `Copy` 完整副本），脚本会自动探测主程序路径、生成启动器并在桌面创建快捷方式。

### 方式二：PowerShell 命令行

#### 1. 创建轻量隔离实例（推荐：不占用额外 ~1 GB 磁盘，跟随主程序更新）
```powershell
.\New-DshInstance.ps1 -Name work
```

#### 2. 创建完整副本实例（程序目录也独立复制，自动排除卸载程序）
```powershell
.\New-DshInstance.ps1 -Name lab -Mode Copy -SourceDir "D:\deepseek" -RootDir "D:\dsh-instances"
```

#### 3. 查看已创建的实例与运行状态
```powershell
.\Get-DshInstances.ps1
```

#### 4. 安全删除指定实例（不会触碰主环境）
```powershell
.\Remove-DshInstance.ps1 -Name work
```

---

## 生成的目录结构

```text
%USERPROFILE%\dsh-instances\<Name>\
├── app\                     # 仅 Copy 模式存在（排除 Uninstall*.exe）
├── home\
│   ├── profiles\desktop\    # DSH_PROFILE_DIR
│   ├── electron-userdata\   # Electron --user-data-dir
│   └── ...                  # 独立的 .credentials.yaml、sessions 等
├── start-<Name>.bat         # 清环境变量 + 注入独立路径的启动脚本
└── instance.json            # 实例元数据（供列表/清理脚本使用）
```

---

## 使用注意事项 / Tips

* **始终通过生成的 `start-<Name>.bat` 或桌面快捷方式启动副本**，不要直接双击 `app\DeepSeek Harness.exe`（直接双击不会注入 `DSH_HOME` 和 `--user-data-dir`，会落回主环境）。
* **双开区分窗口**：建议在副本启动后切换一个与主环境不同的主题颜色，方便同屏辨认。
* **安全边界**：本工具仅包含通用启动与目录隔离脚本，不包含 DeepSeek Harness 程序本体，也不会修改你的主安装目录或默认 `~/.dsh` 数据。

---

## License

[MIT](./LICENSE)

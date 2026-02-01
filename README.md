# KeyTerm

<div align="center">

**现代化的 macOS 原生 SSH 客户端**

一款注重隐私、本地优先的终端工具，采用 SwiftUI 构建

[功能特性](#功能特性) • [快速开始](#快速开始) • [技术栈](#技术栈) • [架构](#架构说明) • [开发路线图](#开发路线图)

</div>

---

## 简介

KeyTerm 是一款为 macOS 设计的原生 SSH 客户端，强调本地数据存储、用户隐私和原生 macOS 体验。应用使用系统 OpenSSH 通过 PTY（伪终端）实现最大兼容性。

### 核心特性

- **原生体验**：完全使用 SwiftUI 构建，遵循 macOS 设计规范
- **隐私优先**：所有数据本地存储，无云同步，密码安全存储于 macOS Keychain
- **系统兼容**：使用系统 `/usr/bin/ssh`，确保与标准 SSH 配置完全兼容
- **沙盒安全**：应用沙盒化，符合 Mac App Store 分发要求

---

## 功能特性

### 已实现 (M0-M3)

- ✅ **SSH 连接管理**
  - 多会话并发连接
  - 密码和密钥认证
  - 自动密码/密钥短语填充（通过 Keychain）
  - Host key 验证和管理

- ✅ **终端功能**
  - 基于 SwiftTerm 的完整终端模拟
  - 文本选择、复制、粘贴
  - 终端尺寸自适应
  - 多标签页支持

- ✅ **主机管理**
  - 主机分组和收藏
  - 标签系统
  - 搜索和过滤
  - ~/.ssh/config 导入

- ✅ **私钥管理**
  - 支持 RSA、ECDSA、Ed25519 密钥
  - 安全作用域书签（security-scoped bookmarks）
  - 密钥短语存储于 Keychain

### 开发中

- 🚧 **M4**: 命令片段、命令面板 (Cmd+K)
- 🚧 **M5**: 端口转发（本地/动态）
- 🚧 **M6**: 偏好设置、App Store 公证

---

## 快速开始

### 系统要求

- macOS 15.0 (Sequoia) 或更高版本
- Xcode 16.0 或更高版本

### 构建

```bash
# 克隆仓库
git clone <repository-url>
cd KeyTerm

# 使用 Xcode 打开
open KeyTerm.xcodeproj

# 或使用命令行构建
xcodebuild -scheme KeyTerm -configuration Debug build
```

### 运行测试

```bash
xcodebuild test -scheme KeyTerm -destination 'platform=macOS'
```

---

## 技术栈

| 组件 | 技术 | 版本 |
|------|------|------|
| UI 框架 | SwiftUI | macOS 15.0+ |
| 终端模拟 | SwiftTerm | 1.5.1 |
| 数据库 | GRDB (SQLite) | 7.9.0 |
| 安全存储 | macOS Keychain | - |
| SSH 实现 | 系统 OpenSSH (PTY) | `/usr/bin/ssh` |

---

## 架构说明

### 核心 SSH 连接流程

```
disconnected → connecting → [waitingForPassword/Passphrase/HostKey] → connected
```

**关键组件：**

- **PTYController**: 管理伪终端 (forkpty) 和 SSH 进程的 I/O
- **PromptDetector**: 使用正则表达式扫描 SSH 输出，检测密码/密钥短语/主机密钥提示
- **SSHSession**: 协调连接、处理状态转换、管理回调
- **KeychainManager**: 安全存储/检索密码和密钥短语

### 数据流（终端 I/O）

```
用户输入 → SwiftTermView → SSHSession.write() → PTYController → SSH 进程
                                                                      ↓
终端显示 ← SwiftTermView ← SSHSession.onOutput ← PTYController ←─────┘
```

### 文件组织

```
KeyTerm/KeyTerm/
├── KeyTermApp.swift              # 应用入口
├── ContentView.swift             # 三栏布局主界面
├── App/
│   ├── AppState.swift            # 全局状态管理 (@Observable)
│   └── Constants.swift           # 应用常量
├── Core/
│   ├── SSH/                      # SSH 核心逻辑
│   └── Importer/                 # SSH 配置导入
├── Data/
│   ├── Database/                 # GRDB 数据库
│   ├── Repositories/             # 数据访问层
│   ├── Keychain/                 # Keychain 封装
│   └── Models/                   # 数据模型
├── Shared/
│   └── Sandbox/                  # 安全作用域书签
└── Features/
    ├── Hosts/                    # 主机列表和编辑器
    ├── Terminal/                 # SwiftTerm 封装
    ├── Settings/                 # 身份和导入 UI
    ├── Sidebar/                  # 侧边栏
    ├── Snippets/                 # 命令片段
    ├── Forwarding/               # 端口转发
    └── CommandPalette/           # 命令面板
```

---

## 开发路线图

### ✅ 已完成

- [x] **M0**: 项目脚手架、数据模型、Keychain 封装
- [x] **M1**: PTY 控制、SSH 执行、提示检测、SwiftTerm 集成
- [x] **M2**: GRDB 数据库、主机 CRUD、三栏 UI、搜索/分组/标签
- [x] **M3**: ~/.ssh/config 导入、私钥管理、安全作用域书签

### 🚧 进行中

- [ ] **M4**: 命令片段、命令面板 (Cmd+K)
- [ ] **M5**: 端口转发（本地/动态）
- [ ] **M6**: 应用设置、App Store 公证

---

## 数据安全

KeyTerm 高度重视用户隐私和数据安全：

- **本地存储**：所有数据存储在本地 SQLite 数据库中
- **无云同步**：不会向任何服务器发送数据
- **Keychain 加密**：密码和密钥短语存储在 macOS Keychain 中
- **应用沙盒**：完全沙盒化，限制文件系统访问
- **安全书签**：使用 security-scoped bookmarks 访问用户选择的私钥文件

**数据库位置**: `~/Library/Application Support/KeyTerm/keyterm.sqlite`
**敏感数据**: 仅存储在 macOS Keychain，从不存储在数据库中

---

## 贡献

欢迎贡献！请查看 [CLAUDE.md](CLAUDE.md) 了解项目架构和开发指南。

### 开发流程

1. Fork 本仓库
2. 创建功能分支 (`git checkout -b feature/amazing-feature`)
3. 提交更改 (`git commit -m 'Add some amazing feature'`)
4. 推送到分支 (`git push origin feature/amazing-feature`)
5. 创建 Pull Request

---

## 许可证

[待添加许可证信息]

---

## 致谢

- [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) - 优秀的 macOS 终端模拟器
- [GRDB](https://github.com/groue/GRDB.swift) - Swift SQLite 工具包

---

<div align="center">

使用 ❤️ 和 SwiftUI 构建

</div>

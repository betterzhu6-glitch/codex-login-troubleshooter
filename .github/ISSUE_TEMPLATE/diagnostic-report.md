---
name: Login / Auth Diagnostic Report
about: 提交脱敏后的 Codex CLI 登录或回调报错日志，协助完善排查指南
title: "[Auth Issue] "
labels: troubleshooting
---

> **安全提醒**：提交前请务必确认日志中不包含 `OPENAI_API_KEY`、`auth.json`、`accessToken`、账号密码或完整个人 IP。

### 1. 运行环境

- **操作系统**：(例如 macOS 15 / Ubuntu 24.04 / Windows 11 WSL2)
- **Codex CLI 版本**：(执行 `codex --version`)
- **鉴权方式**：`OAuth 交互登录` / `API Key 模式`

### 2. 报错现象

（描述触发的步骤和具体报错信息）

### 3. 脱敏自检输出

请运行脱敏自检脚本并粘贴输出结果（macOS / Linux / WSL2 执行 `./scripts/check_env.sh --redact`，Windows PowerShell 执行 `.\scripts\check_env.ps1 -Redact`）：

```text
（粘贴脱敏后的诊断输出）
```

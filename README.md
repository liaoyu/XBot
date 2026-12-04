# XBot

macOS 原生个人 Agent，每个助手有独立的知识库和对话；AI 推理和工具调用由本机 [OpenCode](https://opencode.ai) 完成。

## 需要

- macOS 14+
- Swift 5.9+（从源码构建时）
- 本机 OpenCode CLI（`~/.opencode/bin/opencode`，或 PATH 中的 `opencode`）

## 安装

```bash
./scripts/pack.sh
open dist/XBot.app
```

首次启动会自动拉起本机 OpenCode 服务。若提示找不到 CLI，先安装 OpenCode 再打开应用。

## 用法

- 应用设置里可修改模型
- 每个助手一份工作区（`AGENTS.md`、`knowledge/`、`opencode.json`）

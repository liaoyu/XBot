# AGENTS

改动业务代码后，必须重新编译，并把 App 装进 `/Applications`：

```bash
pkill -x XBot 2>/dev/null || true
./scripts/pack.sh
rm -rf /Applications/XBot.app
cp -R dist/XBot.app /Applications/XBot.app
rm -rf dist/XBot.app
open /Applications/XBot.app
```

# skill-sync

为本机的多个编程 Agent 共享新增的全局技能。这是独立的 Skillshare 辅助工具，不是 Herdr 面板的分支，不需要修改面板或打开 Herdr。当前版本为**按需运行**，不会自行注册定时任务。

## 使用

需要 macOS、系统 Ruby、安装在 `/opt/homebrew/bin/skillshare` 的 Skillshare CLI（已在 v0.38.2 验证）。先用 Skillshare 配置全局 `merge` 模式，使用默认的 `~/.config/skillshare/skills` 作为源目录。目标的 `skills.path` 应为用户主目录下实际存在的绝对路径。Codex 接收技能依赖 `universal` 目标指向 `~/.agents/skills`。

```sh
skillshare status -g
make test      # 在独立临时 HOME 中运行真实 CLI，不改用户的技能库
make init      # 首次运行：记录要保留的原有本地目录。重复执行不会覆盖基线
```

之后，在任一目标的全局技能目录或 `~/.codex/skills` 新建 `<name>/SKILL.md`。文件写完后至少等 5 秒，再在仓库中运行：

```sh
make sync
skillshare status -g
```

`make sync` 是一次真实的文件操作，不是预览。脚本会按当前 Skillshare 配置审计新目录，通过后将目录移动到共享库，原位置换成指向共享库的符号链接，再执行 `skillshare sync -g -q`。分发阶段遵循 Skillshare 的全局配置，可能清理其管理的失效链接。使用前请确认所有目标都是 `merge`，并检查过滤规则。不要把不想让其他 Agent 访问的文件放入待共享目录。脚本不执行技能中附带的程序，也不执行 Git 提交或推送。

## 共享边界

- 只扫描全局技能目录的第一层，目录名以字母或数字开头，其余可含字母、数字、点、连字符、下划线；跳过 `alma-` 前缀和隐藏目录。项目级技能不在范围内。
- 跳过初始化时已有的本地目录、多个来源的同名目录、源库已有的同名项、含符号链接的目录。原目录与共享库须在同一磁盘卷上。
- 若希望新技能保持本地，在首次同步前放入一个空的 `.no-share` 文件。包含 `.git`、`.env`、`.env.*`、`.pem`、`.p12` 或 `.key` 的目录也不收集。这不是通用的敏感数据检测，请勿放入凭据。
- 已共享的文件直接修改即可同步影响各端；单独替换或删除整个目录不属于此流程。部分 Agent 需要开启新会话才刷新技能。CLI 分发失败时，下次运行会重试。
- 不修改 `~/.config/herdr-app/mods/skillshare/`。`Update panel` 与本工具分开维护；升级底层 Skillshare CLI 后建议重新执行 `make test`。

## 状态与维护

基线 `existing.json`、同步记录 `synced.json`、日志 `events.log` 位于 `~/.local/share/skillshare/auto-share/`。如果技能未出现，检查日志和 `skillshare sync -g -n` 预览。脚本只放在仓库中即可运行，无需安装到系统。停止运行即可停止收集，不会撤销已建立的链接。

仓库只维护辅助工具代码，不包含本地技能库、个人配置或日志。`.gitignore` 默认只允许项目文件；添加新的源文件时需同步更新允许列表。

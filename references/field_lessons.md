# Field Lessons — 实战经验（2026-09 清理实录）

来源：一次真实清理。扫描脚本报告可清理 3.4GB，实际人工分析后释放 29GB。
结论：**脚本扫描只覆盖了 12% 的收益，以下是盲区和打法。**

## 1. 扫描盲区：真实世界的"吃空间"模式

以下模式均不在默认扫描类别中，但本次合计释放约 10GB，建议逐项排查：

| 模式 | 实例 | 本次收益 |
|---|---|---|
| 未完成下载半成品 | `*.baiduyun.p.downloading`（百度网盘） | **14.2GB（单文件！）** |
| VS Code 扩展安装包缓存 | `%APPDATA%\Code\CachedExtensionVSIXs` | 1.0GB |
| AI CLI 运行时缓存 | `~\.cache\codex-runtimes` | 1.5GB |
| 疑似应用名的纯缓存目录 | `%LOCALAPPDATA%\puccinialin`（内部只有 Cache/） | 0.8GB |
| 游戏平台更新包残留 | `%LOCALAPPDATA%\perfectworldarena-updater` | 0.5GB |
| 游戏着色器缓存 | `**\Saved\*.ushaderprecache`（UE 系） | 0.9GB |
| 崩溃转储 | `%LOCALAPPDATA%\CrashDumps` | 0.1GB |
| 显卡缓存 | `%LOCALAPPDATA%\NVIDIA\GLCache / DXCache`、`D3DSCache` | 不定，可重建 |
| NuGet HTTP 缓存 | `%LOCALAPPDATA%\NuGet\http-cache`（勿动 global-packages） | 0.15GB |

**通用识别法**：对 `%LOCALAPPDATA%` 和 `%APPDATA%` 下所有目录按大小排名（≥0.3GB），
再逐个判断"纯缓存 / 可迁移数据 / 应用本体"。排名脚本比模式匹配发现得更多。

## 2. 已知文件夹重定向——最大的单点盲区

用户 Desktop 可能被重定向到**任意路径**（本例是 `C:\Desktop` 根目录，32.7GB 个人资料）。
不要假设 `%USERPROFILE%\Desktop`。检测方法：

```powershell
# 读注册表 Shell Folders 拿真实路径
(Get-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders").Desktop
```

重定向的桌面/文档往往是全盘最大的可迁移项。迁移 = 复制 → 校验 → 删源（见第 6 节）。

## 3. 卸载残留判定的三个坑

1. **Steam 游戏不单独注册卸载项**。`AppData\Local\TslGame`（PUBG）看似无主，
   实际游戏装在 `E:\SteamLibrary`。判定游戏数据残留前必须先查
   `Steam\config\libraryfolders.vdf` 列出的库路径。
2. **同名新旧版目录并存**。新版微信用 `Roaming\Tencent\xwechat` + 自定义存储位置
   （`E:\xwechat_files`），旧版 `Roaming\Tencent\WeChat`（XPlugin ~1GB）才是残留。
   且改了存储位置后，新版运行时数据（log/radium 缓存/xplugin）**仍留在 C 盘**，
   属于可部分清理（log+radium 可清，xplugin 保留）。
3. **文件被锁 ≠ 删不掉**。驱动级句柄（反作弊等）锁住个别 db 文件时，
   遍历删除全部未锁文件（try/catch 逐个），再自底向上删空目录，
   最后只留锁定文件提示用户重启后手动删。本例 552MB 这样清掉 98.7%。

## 4. 提权与降级方案

| 操作 | 需管理员 | 无提权时的降级方案 |
|---|---|---|
| `dism /analyzecomponentstore` | 是 | 直接文件统计（注意 WinSxS 硬链接会虚高） |
| `vssadmin list shadowstorage` | 是 | 跳过，提示用户自行查询 |
| 删 `C:\Program Files` 下残留 | 是 | 跳过并记录（<10MB 不值得提权） |
| Temp / AppData 清理 | 否 | — |

用户可能拒绝一切提权操作——计划里要把提权项做成独立可选阶段。

## 5. Temp 清理的正确姿势

不要 `Remove-Item $env:TEMP -Recurse`（正在占用的文件会报错中断）。
正确做法：遍历子项逐个 `try/catch` 删除，被占用文件自然跳过；
前后各统计一次大小报告实际释放量（本例 3.43GB → 0.12GB）。

## 6. 迁移校验协议（先校验后删源）

```
1. 复制（海量小文件用 robocopy /MT:16；Explorer 复制 node_modules 会假死在 0%）
2. 校验：两侧文件数 + 总大小必须一致，再逐文件比对（相对路径 → 大小哈希表）
3. 差异为 0 才删源；目标多出的文件（复制期间新产生）不影响判定
4. node_modules 可排除迁移——到新位置 npm install 即可重建
```

## 7. 环境坑：Git Bash 调 PowerShell

`$_` 会被 Git Bash 提前展开导致语法错误。-Command 参数必须用**单引号**包裹：
```bash
powershell -ExecutionPolicy Bypass -Command 'Get-ChildItem ... | Where-Object { $_.Name }'
```

## 8. 扫描脚本待修复

- 分类条目列表存在重复项（同一路径出现两次），疑似扫描范围重叠；
- `package_cache` 缺上表第 1 节中的常见路径；无"未完成下载"类别；
- 建议增加 `-TopDirs` 模式：对 Local/Roaming 做大小排名辅助人工判断。

## 9. 沟通经验

- 深度清理（DISM/还原点/Installer）用户普遍担心损坏系统——主动解释官方机制
  与最坏影响（丢还原点/不能卸载更新），并提供"只移动不删除"等零风险替代方案；
- 残留清理逐项分组确认（按体积+来源分组，一组一勾选），比逐个问效率高；
- 每步执行前报告预期释放量，执行后报告实际释放量。

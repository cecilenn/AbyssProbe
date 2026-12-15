[![地渊珠宝匠 · 工作台助手 AbyssProbe，点击查看高清封面](docs/AbyssProbe-cover.jpg)](docs/AbyssProbe-cover.png)

**AbyssProbe** 是《[地渊珠宝匠](https://store.steampowered.com/app/3797790/)》的非官方中文 Mod。锤子、铲子用坏了，直接在加工台查看费用和用时，点一下就能维修。支持同款耗材自动续装和宝石组合筛选。

**[国内下载 · Gitee](https://gitee.com/lzpxyces/AbyssProbe/releases/tag/v1.3.0)**　·　**[GitHub 一键安装包 · 8.6 MiB](https://github.com/cecilenn/AbyssProbe/releases/download/v1.3.0/AbyssProbe-1.3.0-OneClick.zip)**　·　[仅下载 Lua 脚本](https://github.com/cecilenn/AbyssProbe/releases/download/v1.3.0/AbyssProbe-1.3.0-scripts.zip)　·　[更新记录](CHANGELOG.md)

> **v1.3.0**　已测试 Steam Windows 版 1.0.6，使用 UE4SS 4.0.0。其他游戏版本的兼容性待确认。第一次安装请选择 **OneClick.zip**，无需另装 UE4SS。

[宝石筛选使用说明](docs/gem-filter.md) · 按矿物类型、宝石种类、等级、品质和破损范围组合筛选。红色内框与商家外框可同时显示。缺少鉴定记录的原石也可能显示主矿物名称。

图中把宝石等级下限设为 8，品质下限设为「卓越」，当前仓库 533 块原石中有 13 块符合条件。

![矿物类型与范围筛选](docs/mineral-filter.png)

## 安装与升级

1. 保存进度并完全退出游戏。下载 [AbyssProbe-1.3.0-OneClick.zip](https://github.com/cecilenn/AbyssProbe/releases/download/v1.3.0/AbyssProbe-1.3.0-OneClick.zip)，右键选择「全部解压」。
2. 打开解压后的文件夹，确认 `Install.cmd`、`Uninstall.cmd` 和 `Files` 在一起。双击 **`Install.cmd`**，等待窗口显示 **`[OK] Install - AbyssProbe 1.3.0`**。
3. 从 Steam 正常启动游戏。进入加工台，拿起一件耐久为 0 的可维修工具，右侧会出现面板。

升级时按相同步骤安装。请保留解压后的文件夹供卸载使用。GitHub 自动生成的 **Source code** 是开发用源码，缺少加载器和可直接运行的安装包。

**找不到游戏目录？** 在 Steam 库右键游戏 →「管理」→「浏览本地文件」。将包含 `GCMC.exe` 的整个文件夹拖到 `Install.cmd` 上，或按窗口提示粘贴目录路径。

<details>
<summary><b>已经安装 UE4SS？展开查看纯脚本安装步骤</b></summary>

1. 退出游戏。下载并解压 [scripts.zip](https://github.com/cecilenn/AbyssProbe/releases/download/v1.3.0/AbyssProbe-1.3.0-scripts.zip)。升级前把旧的 `AbyssProbe` 文件夹备份到 `Mods` 外。
2. 将解压得到的整个 `AbyssProbe` 文件夹复制到游戏目录下的 `GCMC\Binaries\Win64\ue4ss\Mods\`。检查目录结构，避免多套一层文件夹。

```text
Mods/
└── AbyssProbe/
    ├── enabled.txt
    └── Scripts/
        └── main.lua
```

3. 若 `Mods\mods.txt` 已把 AbyssProbe 设为 0，改为 `AbyssProbe : 1`。无需叠加旧版 UI 补丁。

纯脚本包不含加载器。自定义加载器路径请使用自己的 Mods 目录。

</details>

## 在加工台上怎么用

![加工台实机全景，锤子耐久耗尽后，右侧出现维修面板](docs/workbench.png)

<table>
<tr>
<td width="45%"><img src="docs/repair.png" alt="锤子维修示例，维修按钮高亮，费用为 15 千年币，用时 60 分钟，恢复至 480 耐久"></td>
<td valign="top">

**维修工具**

图中的锤子需要 15 千年币和 60 分钟，维修后耐久恢复至 480。以游戏里当前工具的面板为准。

- 点「维修」才会执行。按下和松开要落在同一个按钮上。
- 想晚点再修就点「关闭」。放下或切换工具也会收起窗口。
- 再次拿起损坏的工具即可重新打开面板。

</td>
</tr>
</table>

**[耗材自动续装](docs/auto-refill.md)**

- 黄铜穿刺器、注射器、喷液装置、燃料喷枪和透照仪用尽后优先续装背包里的同款耗材。透照仪支持工作台和柜台。
- 液罐、燃料罐或核心缺货时，确认「制作 1 个」后自动装填。修补脂和腐化接种针仍需在工具台选矿制作，返回工作台后自动查找同款。锯条仍需手动装配。

**按钮变灰**　检查面板上的原因。游戏照常检查蓝图、材料、费用和剩余工作时间，条件满足后面板会刷新。

## 常见问题

**安装成功但没有弹窗？** 桌上放着坏工具不会主动弹窗，先拿起来试试。也可以打开游戏目录下的 `GCMC\Binaries\Win64\ue4ss\UE4SS.log`，搜索 `Workbench UI 1.3.0 loaded` 确认脚本已加载。

**安装器提示 DLL 冲突？** 请保留原文件。已有其他构建的 UE4SS 时，确认兼容性后按上方纯脚本步骤安装。若提示校验失败，请重新下载并完整解压。

**怎样卸载？** 退出游戏。一键安装的玩家双击 `Uninstall.cmd`。手动安装的玩家只需把 `AbyssProbe` 文件夹移出 `Mods`。卸载器保留原有或与其他 Mod 共用的加载器，仅在本包安装的加载器未修改且没有其他 Mod 或 `mods.txt` 时一并移走。

**如何找回被替换的文件？** 一键安装器会将被替换或移走的文件备份到 `GCMC\Binaries\Win64\AbyssProbe-Backups\`。退出游戏，找到对应时间目录下的 `old`，按原相对路径把需要的文件放回 `Win64`。

[反馈问题](https://github.com/cecilenn/AbyssProbe/issues/new) 时，请附上游戏和 Mod 版本、分辨率、使用的工具、复现步骤和报错截图。请遮住用户名和个人路径。

## 关于安装包

一键包使用 Windows PowerShell 5.1 离线安装，将加载器和脚本放入游戏的 `GCMC\Binaries\Win64`，安装器不修改存档。可用 [SHA256SUMS.txt](https://github.com/cecilenn/AbyssProbe/releases/download/v1.3.0/SHA256SUMS.txt) 核对下载文件。

感谢 [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) 提供 Lua 加载支持。随包附带的 UE4SS 4.0.0（构建 `30afe5ff`）采用 [MIT 许可](docs/UE4SS-LICENSE.txt)。游戏及截图中的游戏素材归原权利人所有。

[查看 Lua 源码](AbyssProbe/Scripts/main.lua) · [构建和测试](installer/README.md)

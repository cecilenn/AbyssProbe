# 构建与测试

使用 Windows、Python 3.10 或更高版本，以及系统自带的 Windows PowerShell 5.1。所有命令从仓库根目录执行。

将 [1.1.2 一键包](https://github.com/cecilenn/AbyssProbe/releases/download/v1.1.2/AbyssProbe-1.1.2-OneClick.zip) 放在仓库的上一级目录。构建器仅从这个包提取两个加载器 DLL、配置文件和许可文件，并逐一检查 SHA-256。脚本和安装程序使用本仓库中的源文件。运行以下命令前请关闭游戏。

```powershell
python installer/build.py ../AbyssProbe-1.1.2-OneClick.zip
python installer/test_install.py dist/AbyssProbe-1.1.2-OneClick.zip
```

构建产物写入 `dist/`。测试使用临时目录模拟游戏文件结构，覆盖首次安装、重复运行、升级、备份、共用加载器、卸载、文件冲突和失败回滚。

直接打包纯脚本时，将仓库中的 `AbyssProbe/` 连同空的 `enabled.txt` 放在 ZIP 根目录。安装器目录下的 CMD 和 PowerShell 文件是含占位符的构建模板，请勿直接双击。

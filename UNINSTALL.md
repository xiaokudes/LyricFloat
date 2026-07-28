# 卸载浮词

1. 从菜单栏选择“退出浮词”。
2. 在“应用程序”文件夹中，把“浮词.app”移到废纸篓。

可选：若希望同时清除缓存和设置，可在终端执行：

```sh
rm -rf "$HOME/Library/Application Support/LyricFloat"
defaults delete local.codex.LyricFloat
tccutil reset AppleEvents local.codex.LyricFloat
```

第一条命令只删除浮词下载或导入的歌词缓存；第三条命令重置浮词的 Apple Music 自动化授权。

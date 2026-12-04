# 发布 Blink

## 验证候选版本

1. 在 Xcode 应用目标中核对 Release 的 `MARKETING_VERSION` 与 `CURRENT_PROJECT_VERSION`。DMG 文件名使用 Release 应用的版本信息。
2. 运行 `make check`，再运行 `make dmg`。Debug 构建使用独立的应用标识，并保存在 `.build/xcode`。`make dmg` 会重新构建 Release 并写入 `dist/`。
3. 检查应用签名、架构、最低版本和磁盘映像。将下列命令中的版本换成实际构建版本。

   ```bash
   codesign --verify --strict dist/Blink.app
   lipo -archs dist/Blink.app/Contents/MacOS/Blink
   /usr/libexec/PlistBuddy -c 'Print LSMinimumSystemVersion' dist/Blink.app/Contents/Info.plist
   hdiutil verify dist/Blink-2.3.0.dmg
   shasum -a 256 dist/Blink-2.3.0.dmg
   ```

4. 在 macOS 12.7 和较新的 macOS 上按[验收清单](Testing.md)试用候选包。重点确认 Finder 打开、关闭窗口后重新打开、缩放和设置行为。

## 发布到 GitHub

1. 首次公开前，确认许可证、版权署名及仓库内素材的分发权限。
2. 为通过验证的提交创建与应用版本一致的标签，例如 `v2.3.0`。
3. 在 GitHub Releases 起草版本说明，上传 DMG，附上 SHA-256、支持的系统版本及签名和公证状态。

默认构建使用 ad-hoc 签名，可用于本地测试。面向普通用户分发时，使用 Developer ID Application 签名并完成 Apple 公证，再校验最终上传的 DMG。

## 从本地目录创建首次提交

如果已移除旧的 `.git`，先在 GitHub 创建空仓库，跳过由 GitHub 自动生成 README、许可证和 `.gitignore`。然后在包含 `README.md` 与 `Package.swift` 的项目根目录运行以下命令。

```bash
git init -b main
git add .
git diff --cached --name-status
git commit -m "Initial public release"
git remote add origin https://github.com/YOUR-ACCOUNT/YOUR-REPOSITORY.git
git push -u origin main
```

将示例地址换成实际仓库地址。提交前核对暂存清单，确认包含 `.github/workflows/ci.yml`、`.gitignore` 和 `LICENSE`。源码通过 Git 推送，安装包单独上传到 Releases。网页拖拽上传整个工作目录时，不能依赖本地 `.gitignore` 排除文件。

# 主站静态资源（不入库）

本目录只放两块**必须保留 HTML** 的页面：

```
Resources/
  Boost/      ← D:\StudyHelper\outputs\网页版\boost\ 的 7 个文件
    index.html
    语文.html 数学.html 英语.html 物理.html 化学.html 地理.html
    boost-core.css
    boost-core.js
  Mindmap/    ← 以下 3 个文件
    mindmap.html
    mindmap-kb.js
    mindmap-details.js
```

## 复制命令（Windows，只读源，不修改主站）

```powershell
$src = "D:\StudyHelper\outputs\网页版"
$dst = "<仓库根>\Resources"

Copy-Item "$src\boost\*" "$dst\Boost\" -Force
Copy-Item "$src\mindmap.html" "$dst\Mindmap\" -Force
Copy-Item "$src\mindmap-kb.js" "$dst\Mindmap\" -Force
Copy-Item "$src\mindmap-details.js" "$dst\Mindmap\" -Force
```

## 注意

- 这些文件被 `.gitignore` 排除，**不要提交**（体积大且会随主站更新）。
- CI 只校验 `Resources/Boost/index.html` 与 `Resources/Mindmap/mindmap.html` 存在。
- 知识网格在 `file://` 下无法直接调 `/api/*`，P4 需要注入数据并覆盖 `fetch`，见 `07-六科提高与知识网格-内嵌评估.md`。

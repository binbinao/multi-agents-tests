用 Python + Flask 实现一个简单的 Todo REST API，要求：

1. 数据存储在内存中（使用 list 或 dict）
2. 实现以下接口：
   - `GET /todos` — 获取所有 todo
   - `GET /todos/<id>` — 获取单个 todo
   - `POST /todos` — 创建 todo（body: {"title": "...", "done": false}）
   - `PUT /todos/<id>` — 更新 todo
   - `DELETE /todos/<id>` — 删除 todo
3. 返回 JSON 格式，包含合适的 HTTP 状态码
4. 包含基本的输入校验

请将代码保存到 app.py 文件中。

用 Python 实现一个 LRU Cache 类，要求：

1. 支持 `get(key)` 和 `put(key, value)` 两个方法
2. `get` 返回 key 对应的 value，如果不存在返回 -1
3. `put` 插入或更新 key-value，当缓存满时淘汰最久未使用的 key
4. 构造函数接受 `capacity` 参数指定缓存容量
5. get 和 put 操作的时间复杂度均为 O(1)

请将代码保存到 lru_cache.py 文件中。

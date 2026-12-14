-- Copyright 2026
-- Licensed to the public under the MIT License
--
-- /cgi-bin/luci/linkease/api/ 兼容层（iStoreX 旧路径）
--
-- 背景（2026-12-14 设备实测）：luci-app-istorex 0.6.6 前端同时调用
--   /cgi-bin/luci/istore/...        —— quickstart 0.18.0 上游已注册
--   /cgi-bin/luci/linkease/api/...  —— 上游 0.18.0 已移除该路由
-- 旧做法是整份替换 luci-app-quickstart 的 istore_backend.lua（内容抄自
-- 2024-02 上游，转发到 TCP 127.0.0.1:3038）。quickstart 0.18.0 改为只监听
-- unix socket /var/run/quickstart/http.sock、不再开 3038 →
-- nixio.connect 失败 → 每个请求 500，iStore 首页全部卡片「暂不可用」。
--
-- 本文件不覆盖上游实现：只注册 /linkease/api 入口，在调用上游
-- istore_backend() 前把 REQUEST_URI 前缀改写成 /cgi-bin/luci/istore。
-- 依赖的上游事实（构建期由 system.sh 的 install_istorex_fixes 校验）：
--   1) 模块 luci.controller.istore_backend 导出函数 istore_backend()
--   2) 上游控制器注册了 {"istore"} 路由
-- 移除条件：luci-app-quickstart 重新提供 /linkease/api 路由。

local backend = require "luci.controller.istore_backend"
local http = require "luci.http"

module("luci.controller.linkease_bridge", package.seeall)

function index()
    entry({"linkease", "api"}, call("linkease_bridge")).leaf = true
end

function linkease_bridge()
    if type(backend.istore_backend) ~= "function" then
        http.status(500, "linkease bridge: istore_backend() missing")
        return
    end
    -- 上游 istore_backend() 通过 http.getenv("REQUEST_URI") 取请求行，
    -- luci.http 是普通 Lua 表，字段可在调用期间临时替换。
    local orig_getenv = http.getenv
    http.getenv = function(name)
        local v = orig_getenv(name)
        if name == "REQUEST_URI" and type(v) == "string" then
            return (v:gsub("^/cgi%-bin/luci/linkease/api", "/cgi-bin/luci/istore"))
        end
        return v
    end
    local ok, err = pcall(backend.istore_backend)
    http.getenv = orig_getenv
    if not ok then
        http.status(500, "linkease bridge error: " .. tostring(err))
    end
end

-- MatrixRainUI Safe: reading values from the game.
--
-- On the Forever client many values come back "secret": the addon may hold
-- them and pass them back to the game, but comparing them or doing any math
-- with them is an error. Every value this addon reads from the game and then
-- compares or calculates with goes through here first. A secret, a wrong
-- type or a call that fails gives nil, and the caller uses its own default.
local _, ns = ...
ns = ns or {}

local Safe = {}
ns.Safe = Safe

local issecret = issecretvalue
local type, pcall, select = type, pcall, select

-- v itself, or nil if it is secret.
function Safe.plain(v)
  if v == nil then return nil end
  if issecret and issecret(v) then return nil end
  return v
end
local plain = Safe.plain

-- v if it is a plain number, else nil.
function Safe.number(v)
  v = plain(v)
  if type(v) == "number" and v == v then return v end
  return nil
end
local number = Safe.number

-- v if it is a plain string, else nil.
function Safe.string(v)
  v = plain(v)
  if type(v) == "string" then return v end
  return nil
end

-- First result of fn(...) as a plain number (nil if missing, secret or failing).
function Safe.call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, v = pcall(fn, ...)
  if not ok then return nil end
  return number(v)
end

-- The first n results of a call, each a plain number or nil.
local function numbers(n, ok, ...)
  if not ok then return end
  local a, b, c, d = ...
  if n == 1 then return number(a) end
  if n == 2 then return number(a), number(b) end
  if n == 3 then return number(a), number(b), number(c) end
  return number(a), number(b), number(c), number(d)
end

-- obj:method(...) for methods that return up to four numbers, each plain or nil.
function Safe.method(n, obj, method, ...)
  local fn = obj and obj[method]
  if type(fn) ~= "function" then return end
  return numbers(n, pcall(fn, obj, ...))
end

-- Width and height of a region, plain or nil.
function Safe.size(region)
  local w = Safe.method(1, region, "GetWidth")
  local h = Safe.method(1, region, "GetHeight")
  return w, h
end

-- Left, top, right, bottom of a region, plain or nil.
function Safe.rect(region)
  local l = Safe.method(1, region, "GetLeft")
  local t = Safe.method(1, region, "GetTop")
  local r = Safe.method(1, region, "GetRight")
  local b = Safe.method(1, region, "GetBottom")
  return l, t, r, b
end

return Safe

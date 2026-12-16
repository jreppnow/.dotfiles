-- luassert extends `assert` at runtime, which lua_ls cannot see.
---@diagnostic disable: undefined-field

local changes = require("pr-review.changes")

---@param fields string[]
local function output(fields)
  return table.concat(fields, "\0") .. "\0"
end

describe("changes.parse", function()
  it("assigns line counts across renames", function()
    local parsed = changes.parse(output({
      ":100644 100644 1111111 2222222 R090",
      "old name.txt",
      "名前.txt",
      ":100644 100644 1111111 2222222 M",
      "z.txt",
      "3\t1\t",
      "old name.txt",
      "名前.txt",
      "5\t0\tz.txt",
    }))
    assert.equals(2, #parsed)
    assert.same({ path = "old name.txt", kind = "text" }, parsed[1].base)
    assert.same({ path = "名前.txt", kind = "text" }, parsed[1].head)
    assert.same({ 3, 1 }, { parsed[1].additions, parsed[1].deletions })
    assert.same({ 5, 0 }, { parsed[2].additions, parsed[2].deletions })
  end)

  it("recognises what cannot be shown as text", function()
    local parsed = changes.parse(output({
      ":000000 100644 0000000 1111111 A",
      "image.png",
      ":160000 160000 1111111 2222222 M",
      "module",
      ":120000 100644 1111111 2222222 T",
      "link",
      "-\t-\timage.png",
      "1\t1\tmodule",
      "1\t1\tlink",
    }))
    assert.is_nil(parsed[1].base)
    assert.equals("binary", parsed[1].head.kind)
    assert.equals("submodule", parsed[2].head.kind)
    assert.equals("symlink", parsed[3].base.kind)
    assert.equals("text", parsed[3].head.kind)
  end)

  it("accepts an empty diff", function()
    assert.same({}, changes.parse(""))
  end)
end)

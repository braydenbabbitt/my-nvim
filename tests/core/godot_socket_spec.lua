local helpers = require("tests.helpers")

describe("core.godot_socket", function()
  local godot_socket
  local original_cwd

  before_each(function()
    helpers.setup()
    original_cwd = vim.fn.getcwd()
    package.loaded["core.godot_socket"] = nil
    godot_socket = require("core.godot_socket")
    godot_socket.path = vim.fn.tempname() .. ".pipe"
  end)

  after_each(function()
    godot_socket.stop()
    os.remove(godot_socket.path)
    vim.fn.chdir(original_cwd)
    helpers.teardown()
  end)

  local function listening(path)
    return vim.tbl_contains(vim.fn.serverlist(), path)
  end

  it("listens on a free path", function()
    assert.is_true(godot_socket.start())
    assert.is_true(listening(godot_socket.path))
    assert.is_true(godot_socket.is_active())
  end)

  it("releases the socket on stop", function()
    godot_socket.start()
    godot_socket.stop()
    assert.is_false(listening(godot_socket.path))
    assert.is_nil(vim.uv.fs_stat(godot_socket.path))
    assert.is_false(godot_socket.is_active())
  end)

  it("replaces a stale file left at the path", function()
    local f = assert(io.open(godot_socket.path, "w"))
    f:close()

    assert.is_true(godot_socket.start())
    assert.is_true(godot_socket.is_active())
    assert.are.equal("socket", vim.uv.fs_stat(godot_socket.path).type)
  end)

  it("leaves a socket owned by another Neovim alone", function()
    local job = vim.fn.jobstart({ "nvim", "--headless", "--clean", "--listen", godot_socket.path })
    assert.is_true(helpers.wait_for(function()
      local stat = vim.uv.fs_stat(godot_socket.path)
      return stat ~= nil and stat.type == "socket"
    end, 5000))

    local original_notify = vim.notify
    local levels = {}
    vim.notify = function(_, level)
      table.insert(levels, level)
    end

    local ok, started = pcall(godot_socket.start)
    vim.notify = original_notify

    local other_still_listening = pcall(function()
      local chan = vim.fn.sockconnect("pipe", godot_socket.path, { rpc = true })
      vim.fn.chanclose(chan)
    end)
    vim.fn.jobstop(job)
    vim.fn.jobwait({ job }, 5000)

    assert.is_true(ok)
    assert.is_false(started)
    assert.is_false(godot_socket.is_active())
    assert.are.same({ vim.log.levels.WARN }, levels)
    assert.is_true(other_still_listening)
  end)

  it("treats a second start as a no-op", function()
    godot_socket.start()
    assert.is_true(godot_socket.start())

    local count = #vim.tbl_filter(function(addr)
      return addr == godot_socket.path
    end, vim.fn.serverlist())
    assert.are.equal(1, count)
  end)

  it("treats stop without a socket as a no-op", function()
    assert.has_no.errors(godot_socket.stop)
    assert.is_false(godot_socket.is_active())
  end)

  local function make_project()
    local root = vim.fn.tempname()
    vim.fn.mkdir(root .. "/scenes", "p")
    local f = assert(io.open(root .. "/project.godot", "w"))
    f:close()
    return root
  end

  it("autostarts at a Godot project root", function()
    vim.fn.chdir(make_project())
    godot_socket.autostart()
    assert.is_true(godot_socket.is_active())
  end)

  it("autostarts from a subdirectory of a Godot project", function()
    vim.fn.chdir(make_project() .. "/scenes")
    godot_socket.autostart()
    assert.is_true(godot_socket.is_active())
  end)

  it("does not autostart outside a Godot project", function()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    vim.fn.chdir(dir)
    godot_socket.autostart()
    assert.is_false(godot_socket.is_active())
    assert.is_nil(vim.uv.fs_stat(godot_socket.path))
  end)
end)

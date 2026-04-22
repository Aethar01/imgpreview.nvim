if vim.g.loaded_imgpreview_nvim then
  return
end
vim.g.loaded_imgpreview_nvim = true

vim.api.nvim_create_user_command("ImgPreview", function()
  require("imgpreview").render_hovered_inline()
end, {})

vim.api.nvim_create_user_command("ImgPreviewPopup", function()
  require("imgpreview").render_hovered_popup()
end, {})

vim.api.nvim_create_user_command("ImgPreviewClear", function()
  require("imgpreview").clear()
end, {})

vim.api.nvim_create_user_command("ImgPreviewDebug", function(opts)
  require("imgpreview").debug_show(opts.args)
end, { nargs = 1, complete = "file" })

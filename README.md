# imgpreview.nvim

Preview local image files inside Neovim using the Kitty graphics protocol.

## Features

- Inline preview for the image path under the cursor
- Popup preview for the image path under the cursor
- Supports `png`, `jpg`, `jpeg`, `webp`, `gif`, `bmp`, `tif`, `tiff`, and `avif`

## Requirements

- A terminal with Kitty graphics protocol support

Currently detected terminals include:

- Kitty
- Ghostty
- WezTerm

If your terminal supports the protocol but is not detected automatically, you can set `force_terminal_support = true`.

## Installation

```lua
vim.pack.add({
  { src = "https://github.com/Aethar01/imgpreview.nvim.git" },
})

require("imgpreview").setup()
```

## Usage

Commands:

- `:ImgPreview` renders the image under the cursor inline
- `:ImgPreviewPopup` renders the image under the cursor in a popup
- `:ImgPreviewClear` clears any active preview
- `:ImgPreviewDebug {path}` renders a specific image for debugging

Lua:

```lua
local imgpreview = require("imgpreview")

imgpreview.render_hovered_inline()
imgpreview.render_hovered_popup()
imgpreview.clear()
```

Example mappings:

```lua
vim.keymap.set("n", "<leader>pi", function()
  require("imgpreview").render_hovered_inline()
end, { desc = "Preview image inline" })

vim.keymap.set("n", "<leader>pp", function()
  require("imgpreview").render_hovered_popup()
end, { desc = "Preview image popup" })

vim.keymap.set("n", "<leader>pc", function()
  require("imgpreview").clear()
end, { desc = "Clear image preview" })
```

## Configuration

Default configuration:

```lua
require("imgpreview").setup({
  cell_width_to_height_ratio = 0.5,
  transport = "file",
  warn_on_unsupported_terminal = true,
  force_terminal_support = nil,
  inline = {
    max_width_cells = 40,
    max_height_rows = 18,
    min_width_cells = 12,
    position = "below",
    top_padding_rows = 0,
    gutter_padding = 0,
  },
  popup = {
    max_width_cells = 60,
    max_height_rows = 20,
    min_width_cells = 20,
    border = "rounded",
    position = "center",
    cursor_anchor = "bottom-left",
  },
  supported_extensions = {
    png = true,
    jpg = true,
    jpeg = true,
    webp = true,
    gif = true,
    bmp = true,
    tif = true,
    tiff = true,
    avif = true,
  },
})
```

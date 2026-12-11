vim.filetype.add({
  extension = {
    pengu = "pengu",
  },
  pattern = {
    [".*%.d%.pengu$"] = "pengu",
  },
})

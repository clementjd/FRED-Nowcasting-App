# test_dir changes the working directory, so source relative to the project root.
root <- normalizePath(file.path("..", ".."))
old <- getwd()
setwd(root)
source("R/bootstrap.R")
setwd(old)

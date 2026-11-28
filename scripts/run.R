if (file.exists(".Renviron")) readRenviron(".Renviron")
source("R/bootstrap.R")
port <- as.integer(Sys.getenv("PORT", unset = "3838"))
shiny::runApp(".", host = "127.0.0.1", port = port, launch.browser = interactive())

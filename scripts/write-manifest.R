# Run from the project root after changing runtime files or locked dependencies.
# The app's Linux manifest uses binaries to avoid compiling Stan in small builds;
# renv.lock retains its portable CRAN URL for local restores on macOS/Windows.
local({
  source('R/bootstrap.R')
  if (!requireNamespace('rsconnect', quietly=TRUE)) stop('Install rsconnect to regenerate the deployment manifest.')
  files <- c('app.R', 'DESCRIPTION', 'renv.lock', list.files('R',pattern='\\.R$',full.names=TRUE),
    list.files('www',recursive=TRUE,full.names=TRUE))
  rsconnect::writeManifest(appDir=getwd(), appFiles=files, appMode='shiny', quiet=TRUE)
  manifest <- jsonlite::read_json('manifest.json')
  binary_repo <- 'https://packagemanager.posit.co/cran/__linux__/jammy/latest'
  for (p in names(manifest$packages)) {
    if (identical(manifest$packages[[p]]$Source,'CRAN')) manifest$packages[[p]]$Repository <- binary_repo
  }
  manifest$platform <- '4.5'
  manifest$environment$r$requires <- '~=4.5.0'
  jsonlite::write_json(manifest, 'manifest.json', auto_unbox=TRUE, pretty=TRUE, null='null')
  cat('Wrote Connect Cloud manifest with Ubuntu 22.04 binary repository.\n')
})

# Run from the project root after changing runtime files or installed dependencies.
local({
  source('R/bootstrap.R')
  if (!requireNamespace('rsconnect', quietly=TRUE)) stop('Install rsconnect to regenerate the deployment manifest.')
  if (!identical(as.character(utils::packageVersion('RcppParallel')), '5.1.11-2'))
    stop('Install RcppParallel 5.1.11-2 before regenerating this experimental manifest.')
  files <- c('app.R', 'DESCRIPTION', list.files('R',pattern='\\.R$',full.names=TRUE),
    list.files('www',recursive=TRUE,full.names=TRUE))
  rsconnect::writeManifest(appDir=getwd(), appFiles=files, appMode='shiny',
    dependencyResolution='library', quiet=TRUE)
  manifest <- jsonlite::read_json('manifest.json')
  cran_repo <- 'https://cloud.r-project.org'
  for (p in names(manifest$packages)) {
    if (identical(manifest$packages[[p]]$Source,'CRAN')) manifest$packages[[p]]$Repository <- cran_repo
  }
  manifest$environment$r$requires <- '~=4.5.0'
  jsonlite::write_json(manifest, 'manifest.json', auto_unbox=TRUE, pretty=TRUE, null='null')
  cat('Wrote Connect Cloud manifest with CRAN repository.\n')
})

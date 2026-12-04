# Run from the project root after changing runtime files or installed dependencies.
local({
  source('R/bootstrap.R')
  if (!requireNamespace('rsconnect', quietly=TRUE)) stop('Install rsconnect to regenerate the deployment manifest.')
  if (!'dependencyResolution' %in% names(formals(rsconnect::writeManifest)))
    stop('Update rsconnect to a version supporting library dependency resolution before regenerating.')
  previous <- if (file.exists('manifest.json')) jsonlite::read_json('manifest.json') else NULL
  refresh_engine <- '--refresh-engine' %in% commandArgs(trailingOnly=TRUE)
  # Chat packages must be refreshed together. Keep existing records only for
  # packages still required by the current app; retired-engine orphans disappear.
  installed <- utils::installed.packages()
  chat <- c('commons', 'shinychat', 'ellmer')
  chat <- unique(c(chat, unlist(tools::package_dependencies(chat, db=installed, recursive=TRUE))))
  retired <- c('prophet', 'rstan', 'rstantools', 'StanHeaders', 'RcppParallel', 'cmdstanr')
  files <- c('app.R', 'DESCRIPTION', list.files('R',pattern='\\.R$',full.names=TRUE),
    list.files('www',recursive=TRUE,full.names=TRUE))
  rsconnect::writeManifest(appDir=getwd(), appFiles=files, appMode='shiny',
    dependencyResolution='library', quiet=TRUE)
  manifest <- jsonlite::read_json('manifest.json')
  # rsconnect may add generated bundle-only files such as .Rbuildignore. The
  # Git-backed deployment can only load the explicit runtime files in this repo.
  stopifnot(all(files %in% names(manifest$files)))
  manifest$files <- manifest$files[files]
  if (any(names(manifest$packages) %in% retired))
    stop('The deployment unexpectedly includes a retired Prophet/Stan dependency. Review the runtime imports.')
  if (!is.null(previous) && !refresh_engine) {
    keep <- setdiff(intersect(names(previous$packages), names(manifest$packages)), chat)
    manifest$packages[keep] <- previous$packages[keep]
    manifest$platform <- previous$platform
    cat('Preserved deployed engine package records; refreshed chat dependencies.\n')
  }
  cran_repo <- 'https://cloud.r-project.org'
  for (p in names(manifest$packages)) {
    if (identical(manifest$packages[[p]]$Source,'CRAN')) manifest$packages[[p]]$Repository <- cran_repo
  }
  manifest$environment$r$requires <- '~=4.5.0'
  jsonlite::write_json(manifest, 'manifest.json', auto_unbox=TRUE, pretty=TRUE, null='null')
  cat('Wrote Connect Cloud manifest with CRAN repository.\n')
})

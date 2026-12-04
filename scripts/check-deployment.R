# Validate exactly the file/package inventory Connect Cloud reads from the manifest.
local({
  source('R/bootstrap.R')
  metadata_only <- '--metadata-only' %in% commandArgs(trailingOnly=TRUE)
  manifest <- jsonlite::read_json('manifest.json')
  files <- names(manifest$files)
  runtime <- c('app.R', 'DESCRIPTION', list.files('R', pattern='\\.R$', full.names=TRUE),
    list.files('www', recursive=TRUE, full.names=TRUE))
  stopifnot(manifest$metadata$appmode == 'shiny', manifest$platform == '4.5.1',
    all(runtime %in% files), all(file.exists(files)),
    !any(grepl('(^|/)(\\.Renviron|\\.env|\\.library|storage|services|\\.git)(/|$)', files)))
  for (f in files) if (!identical(unname(tools::md5sum(f)), manifest$files[[f]]$checksum))
    stop('Stale deployment checksum: ', f)
  packages <- names(manifest$packages)
  required <- c(required_packages, 'rstan', 'rstantools', 'StanHeaders', 'RcppParallel')
  stopifnot(all(required %in% packages), !'cmdstanr' %in% packages)
  supplied <- c('R', rownames(installed.packages(priority=c('base','recommended'))))
  for (p in packages) {
    record <- manifest$packages[[p]]
    stopifnot(identical(record$description$Package, p), record$Source %in% c('CRAN','Repository','github'))
    if (!metadata_only) stopifnot(identical(as.character(utils::packageVersion(p)), record$description$Version))
    if (identical(record$Source,'CRAN')) stopifnot(identical(record$Repository,
      'https://cloud.r-project.org'))
    fields <- as.character(unlist(record$description[c('Depends','Imports','LinkingTo')], use.names=FALSE))
    deps <- trimws(gsub('\\s*\\(.*\\)', '', unlist(strsplit(fields, ','))))
    missing <- setdiff(deps[nzchar(deps)], c(packages, supplied))
    if (length(missing)) stop('Manifest missing dependencies of ', p, ': ', paste(missing, collapse=', '))
    if (identical(record$Source, 'github')) stopifnot(grepl('^[a-f0-9]{40}$', record$description$RemoteSha))
  }
  if (metadata_only) {
    cat('Deployment file checksums and dependency closure passed. Installed versions and runtime were not checked.\n')
    return(invisible(NULL))
  }
  # Load only bundled sources from a temporary app directory. No local project
  # source paths, .Renviron, model checkpoints, or saved experiments are copied.
  bundle <- tempfile('fred-deployment-'); dir.create(bundle)
  for (f in files) {
    dest <- file.path(bundle,f); dir.create(dirname(dest), recursive=TRUE, showWarnings=FALSE)
    stopifnot(file.copy(f,dest))
  }
  old <- getwd()
  on.exit({ future::plan(future::sequential); setwd(old); unlink(bundle, recursive=TRUE) })
  setwd(bundle)
  app_env <- new.env(parent=globalenv())
  app <- source('app.R', local=app_env)$value
  stopifnot(inherits(app,'shiny.appobj'))
  # Exercise the same independent R-process boundary used by Shiny jobs.
  job <- future::future({
    setwd(bundle); source('R/bootstrap.R')
    x <- demo_snapshot()
    fit <- fit_model('prophet', utils::head(x$data,48L), 'Monthly', 3L, seasonal=FALSE)
    stopifnot(identical(fit$engine$backend,'rstan'), all(is.finite(predict_model(fit)$point)))
    list(backend=fit$engine$backend, rstan=as.character(utils::packageVersion('rstan')))
  }, globals=list(bundle=bundle), seed=TRUE)
  result <- future::value(job)
  cat('Deployment manifest, dependency closure, bundled Shiny startup, and background Prophet forecast passed.\n')
  cat('Prophet backend:', result$backend, '| rstan:', result$rstan, '\n')
})

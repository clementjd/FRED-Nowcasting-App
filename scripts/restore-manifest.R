local({
  manifest <- jsonlite::read_json('manifest.json')
  records <- lapply(manifest$packages, function(package) {
    record <- package$description
    for (field in c('Depends', 'Imports', 'LinkingTo', 'Suggests')) {
      if (!is.null(record[[field]]))
        record[[field]] <- trimws(strsplit(record[[field]], ',', fixed=TRUE)[[1]])
    }
    if (identical(package$Source, 'CRAN')) {
      record$Source <- 'Repository'
      record$Repository <- 'CRAN'
    } else if (identical(package$Source, 'github')) {
      record$Source <- 'GitHub'
    } else {
      stop('Unsupported manifest package source: ', package$Source)
    }
    record
  })
  repos <- getOption('repos')
  lock <- list(R=list(Version=manifest$platform, Repositories=lapply(names(repos),
    function(name) list(Name=name, URL=unname(repos[[name]])))), Packages=records)
  dir.create('.library', showWarnings=FALSE)
  # Reading a lockfile lets renv normalize repository records before restoring.
  # Passing the raw list leaves Name/URL records unnormalized in current renv.
  lock_path <- tempfile(fileext='.lock')
  on.exit(unlink(lock_path), add=TRUE)
  jsonlite::write_json(lock, lock_path, auto_unbox=TRUE, pretty=TRUE)
  renv::restore(project=getwd(), library='.library', lockfile=lock_path, prompt=FALSE)
})

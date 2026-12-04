# Compare the same raw DESCRIPTION Version field recorded by rsconnect. R's
# packageVersion() parses '-' as a component separator, so converting that
# numeric version back to text changes e.g. 1.87.0-1 into 1.87.0.1.
deployment_version_mismatches <- function(packages, libraries = .libPaths()) {
  mismatches <- character()
  for (name in names(packages)) {
    expected <- packages[[name]]$description$Version
    path <- find.package(name, lib.loc = libraries, quiet = TRUE)
    actual <- if (length(path)) suppressWarnings(utils::packageDescription(name,
      lib.loc = dirname(path), fields = "Version")) else NA_character_
    if (length(actual) != 1L || is.na(actual) || !identical(actual, expected)) {
      installed <- if (length(actual) == 1L && !is.na(actual)) actual else "not installed"
      location <- if (length(path)) path else "not found in active libraries"
      mismatches <- c(mismatches, paste0(name, ": manifest=", expected,
        "; installed=", installed, "; library=", location))
    }
  }
  mismatches
}

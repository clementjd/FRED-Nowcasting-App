source(file.path(root, "scripts", "deployment-versions.R"), local = TRUE)

testthat::test_that("deployment validation preserves the raw spelling of hyphenated package versions", {
  raw <- utils::packageDescription("BH", fields = "Version")
  testthat::expect_match(raw, "-", fixed = TRUE)
  # This is the original bug: the installed release is correct even though its
  # numeric representation has different text from the deployment DESCRIPTION.
  testthat::expect_false(identical(raw, as.character(utils::packageVersion("BH"))))
  packages <- list(BH = list(description = list(Version = raw)))
  testthat::expect_length(deployment_version_mismatches(packages), 0L)
  packages$BH$description$Version <- "0.0.0"
  mismatches <- deployment_version_mismatches(packages)
  testthat::expect_length(mismatches, 1L)
  testthat::expect_match(mismatches, "BH: manifest=0.0.0", fixed = TRUE)
  testthat::expect_match(mismatches, paste0("installed=", raw), fixed = TRUE)
  testthat::expect_match(mismatches, "library=", fixed = TRUE)
})

testthat::test_that("deployment diagnostics identify all mismatches and active-library precedence", {
  first <- withr::local_tempdir(); second <- withr::local_tempdir()
  for (library in c(first, second)) dir.create(file.path(library, "fixture"))
  writeLines(c("Package: fixture", "Version: 1.2-3", "Title: Fixture", "Description: Fixture."),
    file.path(first, "fixture", "DESCRIPTION"))
  writeLines(c("Package: fixture", "Version: 9.9", "Title: Fixture", "Description: Fixture."),
    file.path(second, "fixture", "DESCRIPTION"))
  packages <- list(fixture = list(description = list(Version = "1.2-3")))
  testthat::expect_length(deployment_version_mismatches(packages, c(first, second)), 0L)
  packages$missingfixture <- list(description = list(Version = "1.0"))
  mismatches <- deployment_version_mismatches(packages, c(second, first))
  testthat::expect_length(mismatches, 2L)
  testthat::expect_match(mismatches[[1L]], "fixture: manifest=1.2-3; installed=9.9", fixed = TRUE)
  testthat::expect_match(mismatches[[1L]], second, fixed = TRUE)
  testthat::expect_match(mismatches[[2L]], "missingfixture: manifest=1.0; installed=not installed", fixed = TRUE)
})

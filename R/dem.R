#' Get elevation data from Mapterhorn
#'
#' Downloads the elevation of a bounding box as a matrix that can be passed
#' directly to rayshader.
#'
#' @section Credit:
#' **You need to credit the data sources when you publish anything made with the
#' data.** Mapterhorn is built from many open datasets, and many of their
#' licenses require attribution. Showing [mapterhorn_credit()], which refers to
#' the full list of the sources at <https://mapterhorn.com/attribution/>, is the
#' easiest way to do this.
#'
#' @param bbox Bounding box in longitude and latitude,
#'   `c(xmin, ymin, xmax, ymax)`. It cannot cross the 180th meridian.
#' @param zoom Zoom level. One level up doubles the resolution. Zoom levels up
#'   to 12 are available worldwide, and up to 18 in some regions (see
#'   <https://mapterhorn.com/coverage/>). By default, the level is chosen so that
#'   the longer side of the result is around 500 to 1000 pixels, up to 12.
#'
#' @returns
#' A numeric matrix of elevation in meters. Rows are from west to east and
#' columns are from north to south, as rayshader expects. The data is in the Web
#' Mercator projection. The sea is usually 0. Above zoom 12, places without data
#' are `NA`. The matrix has these attributes:
#'
#' * `zscale`: the size of a pixel in meters at the center of `bbox`. Pass this
#'   to the `zscale` argument of rayshader's functions to get the true scale.
#' * `credit`: the same text as [mapterhorn_credit()].
#'
#' @examplesIf interactive()
#' # Mt. Fuji
#' dem <- mapterhorn_dem(c(138.65, 35.28, 138.81, 35.44))
#'
#' image(dem[, ncol(dem):1], asp = ncol(dem) / nrow(dem), axes = FALSE)
#' title(sub = mapterhorn_credit())
#' @export
mapterhorn_dem <- function(bbox, zoom = NULL) {
  bbox <- as.numeric(bbox)
  if (
    length(bbox) != 4 || anyNA(bbox) || bbox[1] >= bbox[3] || bbox[2] >= bbox[4] ||
      any(abs(bbox[c(1, 3)]) > 180) || any(abs(bbox[c(2, 4)]) > 85.05)
  ) {
    stop(
      "`bbox` must be c(xmin, ymin, xmax, ymax) in longitude and latitude, ",
      "and the latitude must be within \u00b185.05",
      call. = FALSE
    )
  }

  # Web Mercator coordinates from 0 to 1. y is from north to south.
  x <- bbox[c(1, 3)] / 360 + 0.5
  y <- 0.5 - asinh(tan(bbox[c(4, 2)] * pi / 180)) / (2 * pi)

  if (is.null(zoom)) {
    zoom <- floor(log2(1024 / 512 / max(diff(x), diff(y))))
    zoom <- min(max(zoom, 0), 12)
  }
  if (!is.numeric(zoom) || length(zoom) != 1 || !zoom %in% 0:18) {
    stop("`zoom` must be an integer from 0 to 18", call. = FALSE)
  }

  # The first and the last of the pixels and tiles to cover, starting from 0
  n_pixels <- 512 * 2^zoom
  px <- c(floor(x[1] * n_pixels), ceiling(x[2] * n_pixels) - 1)
  py <- c(floor(y[1] * n_pixels), ceiling(y[2] * n_pixels) - 1)
  tx <- px %/% 512
  ty <- py %/% 512
  nx <- diff(tx) + 1
  ny <- diff(ty) + 1
  if (nx * ny > 256) {
    stop(
      "Too many tiles (", nx * ny, "). ",
      "Use a smaller `bbox` or a lower `zoom`",
      call. = FALSE
    )
  }

  tiles <- expand.grid(x = tx[1]:tx[2], y = ty[1]:ty[2])
  tiles$url <- archive_url(zoom, tiles$x, tiles$y)

  # Up to zoom 12, tiles are omitted only on the open sea. Above it, tiles can be
  # missing, or even the archive, because the available zoom depends on the place.
  is_global <- zoom <= 12
  dem <- matrix(if (is_global) 0 else NA_real_, 512 * nx, 512 * ny)
  for (t in split(tiles, tiles$url)) {
    data <- pmtiles_read(t$url[1], zoom, t$x, t$y, optional = !is_global)
    for (i in which(lengths(data) > 0)) {
      dem[
        (t$x[i] - tx[1]) * 512 + 1:512,
        (t$y[i] - ty[1]) * 512 + 1:512
      ] <- decode_terrarium(data[[i]])
    }
  }
  dem <- dem[
    px[1]:px[2] - tx[1] * 512 + 1,
    py[1]:py[2] - ty[1] * 512 + 1,
    drop = FALSE
  ]

  if (all(is.na(dem))) {
    stop("No data at zoom ", zoom, ". Try a lower `zoom`", call. = FALSE)
  }
  if (anyNA(dem)) {
    warning(
      "Some places have no data at zoom ", zoom, " and are filled with NA. ",
      "Try a lower `zoom`",
      call. = FALSE
    )
  }

  message(
    "Please credit the data sources when you publish the result: ",
    mapterhorn_credit()
  )

  earth_circumference <- 2 * pi * 6378137
  latitude <- mean(bbox[c(2, 4)]) * pi / 180
  attr(dem, "zscale") <- earth_circumference * cos(latitude) / n_pixels
  attr(dem, "credit") <- mapterhorn_credit()
  dem
}

#' Credit text for Mapterhorn
#'
#' Show this text on or near anything you publish using the data, for example in
#' the title of a figure. The URL has the full list of the original data sources,
#' many of which require attribution.
#'
#' @returns A string.
#' @examples
#' mapterhorn_credit()
#' @export
mapterhorn_credit <- function() {
  "\u00a9 Mapterhorn (https://mapterhorn.com/attribution/)"
}

# Zoom levels up to 12 are in a single archive. The others are split into the
# archives by the tiles of zoom 6.
archive_url <- function(zoom, x, y) {
  name <- if (zoom <= 12) {
    rep("planet", length(x))
  } else {
    sprintf("6-%d-%d", x %/% 2^(zoom - 6), y %/% 2^(zoom - 6))
  }
  paste0("https://download.mapterhorn.com/", name, ".pmtiles")
}

# https://github.com/tilezen/joerd/blob/master/docs/formats.md#terrarium
decode_terrarium <- function(x) {
  # The dimensions are channel (RGBA), x, and y
  rgba <- webp::read_webp(x, numeric = FALSE)
  # A matrix product is faster than extracting each channel
  elevation <- c(256, 1, 1 / 256, 0) %*% matrix(as.numeric(rgba), 4) - 32768
  dim(elevation) <- dim(rgba)[2:3]
  elevation
}

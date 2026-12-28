#' Get elevation data from Mapterhorn
#'
#' Downloads the elevation of a bounding box as a matrix that can be passed
#' directly to rayshader. To color it with the imagery of the same place, use
#' [mapterhorn_imagery()].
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
  planet_zoom <- 12
  grid <- tile_grid(bbox, zoom, max_zoom = 18)
  tiles <- read_tiles(grid, "", planet_zoom, split_zoom = 6)

  # Up to `planet_zoom`, tiles are omitted only on the open sea. Above it, tiles
  # can be missing, or even the archive, because the available zoom depends on the
  # place.
  is_global <- grid$zoom <= planet_zoom
  if (!is_global) {
    check_missing(tiles, grid$zoom)
  }

  dem <- matrix(if (is_global) 0 else NA_real_, grid$width, grid$height)
  for (i in which(lengths(tiles) > 0)) {
    p <- tile_pixels(grid, i)
    dem[p$x, p$y] <- decode_terrarium(tiles[[i]])[p$tile_x, p$tile_y]
  }
  message_credit()

  earth_circumference <- 2 * pi * 6378137
  attr(dem, "zscale") <- earth_circumference * cos(grid$latitude * pi / 180) / grid$n_pixels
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

# https://github.com/tilezen/joerd/blob/master/docs/formats.md#terrarium
decode_terrarium <- function(x) {
  # The dimensions are channel (RGBA), x, and y
  rgba <- webp::read_webp(x, numeric = FALSE)
  # A matrix product is faster than extracting each channel
  elevation <- c(256, 1, 1 / 256, 0) %*% matrix(as.numeric(rgba), 4) - 32768
  dim(elevation) <- dim(rgba)[2:3]
  elevation
}

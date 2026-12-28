#' Get imagery from Mapterhorn
#'
#' Downloads the true-color satellite or aerial imagery of a bounding box as an
#' array. With the same `bbox` and `zoom`, it covers exactly the same pixels as
#' [mapterhorn_dem()].
#'
#' @section Using with rayshader:
#' rayshader treats the values of a plain array as linear, not sRGB, so the colors
#' get too bright. It also doesn't accept `NA`. To avoid these, convert the array
#' with the rayimage package, which is installed with rayshader. This makes `NA`
#' black.
#'
#' ```r
#' imagery |>
#'   rayimage::ray_read_image(
#'     source_linear = FALSE, assume_colorspace = rayimage::CS_SRGB
#'   ) |>
#'   rayshader::plot_3d(dem, zscale = attr(dem, "zscale"))
#' ```
#'
#' @inheritSection mapterhorn_dem Credit
#'
#' @inheritParams mapterhorn_dem
#' @param zoom Zoom level. One level up doubles the resolution. Zoom levels up
#'   to 12 are available worldwide, 13 on most land within about 56 degrees of
#'   the equator, and up to 20 in Switzerland. By default, the level is the same
#'   as the default of [mapterhorn_dem()].
#'
#' @returns
#' A numeric array of height x width x 3 (red, green, and blue) with sRGB values
#' from 0 to 1. Rows are from north to south and columns are from west to east, which
#' is the order rayshader and [grDevices::as.raster()] expect. Note that this is
#' the transpose of [mapterhorn_dem()]. The data is in the Web Mercator
#' projection. Places without data are `NA`, which need to be
#' replaced before using [grDevices::as.raster()]. The array has this attribute:
#'
#' * `credit`: the same text as [mapterhorn_credit()].
#'
#' @examplesIf interactive()
#' # The Matterhorn
#' imagery <- mapterhorn_imagery(c(7.63, 45.96, 7.69, 46.00))
#'
#' plot(as.raster(imagery))
#' title(sub = mapterhorn_credit())
#' @export
mapterhorn_imagery <- function(bbox, zoom = NULL) {
  grid <- tile_grid(bbox, zoom, max_zoom = 20)
  tiles <- read_tiles(grid, "imagery/", planet_zoom = 13, split_zoom = 7)

  check_missing(tiles, grid$zoom)

  imagery <- array(NA_real_, c(grid$height, grid$width, 3))
  for (i in which(lengths(tiles) > 0)) {
    p <- tile_pixels(grid, i)
    # Drop the alpha channel, which is always opaque
    imagery[p$y, p$x, ] <- webp::read_webp(tiles[[i]])[p$tile_y, p$tile_x, 1:3]
  }
  message_credit()

  attr(imagery, "credit") <- mapterhorn_credit()
  imagery
}

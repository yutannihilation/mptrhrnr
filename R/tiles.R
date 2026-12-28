# The tiles and the pixels to cover a bounding box. This is shared by the elevation
# and the imagery so that the results for the same `bbox` and `zoom` overlap
# exactly.
#
# * `zoom`: the zoom level, chosen automatically if NULL is given
# * `n_pixels`: the width of the world in pixels
# * `tile_x`, `tile_y`: the position of each tile in the world
# * `left`, `top`: the position of the first pixel in the world, starting from 0
# * `width`, `height`: the size of the result in pixels
# * `latitude`: the latitude of the center in degrees
tile_grid <- function(bbox, zoom, max_zoom) {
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
  if (!is.numeric(zoom) || length(zoom) != 1 || !zoom %in% 0:max_zoom) {
    stop("`zoom` must be an integer from 0 to ", max_zoom, call. = FALSE)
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
  list(
    zoom = zoom,
    n_pixels = n_pixels,
    tile_x = tiles$x,
    tile_y = tiles$y,
    left = px[1],
    top = py[1],
    width = diff(px) + 1,
    height = diff(py) + 1,
    latitude = mean(bbox[c(2, 4)])
  )
}

# Get the tiles of a grid as a list of raw vectors. Missing tiles are NULL.
#
# Zoom levels up to `planet_zoom` are in a single archive. The others are split
# into the archives by the tiles of `split_zoom`, which exist only in some places.
read_tiles <- function(grid, folder, planet_zoom, split_zoom) {
  is_planet <- grid$zoom <= planet_zoom
  name <- if (is_planet) {
    rep("planet", length(grid$tile_x))
  } else {
    n <- 2^(grid$zoom - split_zoom)
    sprintf("%d-%d-%d", split_zoom, grid$tile_x %/% n, grid$tile_y %/% n)
  }
  url <- paste0("https://download.mapterhorn.com/", folder, name, ".pmtiles")

  tiles <- vector("list", length(url))
  for (i in split(seq_along(url), url)) {
    tiles[i] <- pmtiles_read(
      url[i[1]], grid$zoom, grid$tile_x[i], grid$tile_y[i],
      optional = !is_planet
    )
  }
  tiles
}

# The pixels of the i-th tile inside the bounding box. `x` and `y` are the
# positions in the result, and `tile_x` and `tile_y` are the ones in the tile.
# Copying only these doesn't need a temporary array to crop.
tile_pixels <- function(grid, i) {
  left <- grid$tile_x[i] * 512 - grid$left
  top <- grid$tile_y[i] * 512 - grid$top
  x <- seq(max(left, 0) + 1, min(left + 512, grid$width))
  y <- seq(max(top, 0) + 1, min(top + 512, grid$height))
  list(x = x, y = y, tile_x = x - left, tile_y = y - top)
}

check_missing <- function(tiles, zoom) {
  is_missing <- lengths(tiles) == 0
  if (all(is_missing)) {
    stop("No data at zoom ", zoom, ". Try a lower `zoom`", call. = FALSE)
  }
  if (any(is_missing)) {
    warning(
      "Some places have no data at zoom ", zoom, " and are filled with NA. ",
      "Try a lower `zoom`",
      call. = FALSE
    )
  }
}

message_credit <- function() {
  message(
    "Please credit the data sources when you publish the result: ",
    mapterhorn_credit()
  )
}

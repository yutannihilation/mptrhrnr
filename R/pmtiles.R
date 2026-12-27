# A minimal reader for PMTiles v3
# https://github.com/protomaps/PMTiles/blob/main/spec/v3/spec.md
#
# Offsets and tile IDs can exceed the range of integer, so they are doubles,
# which are exact up to 2^53.

# Get tiles as a list of raw vectors. Tiles not in the archive are NULL. If
# `optional` is TRUE, it's not an error that the archive itself doesn't exist.
pmtiles_read <- function(url, z, x, y, optional = FALSE) {
  tiles <- vector("list", length(x))

  # The header and the root directory are always within the first 16 KiB.
  head <- read_range(url, 0, 16384, optional)
  if (is.null(head)) {
    return(tiles)
  }
  header <- parse_header(head)
  root <- parse_directory(head[header$root_offset + seq_len(header$root_size)])

  entries <- find_entries(url, header, root, tile_id(z, x, y))
  found <- which(!is.na(entries$offset))
  tiles[found] <- read_ranges(
    url,
    header$tile_offset + entries$offset[found],
    entries$size[found]
  )
  tiles
}

parse_header <- function(x) {
  if (!identical(x[1:8], c(charToRaw("PMTiles"), as.raw(3)))) {
    stop("Not a PMTiles v3 archive", call. = FALSE)
  }
  # 0x02 is gzip
  if (x[98] != 2) {
    stop("Unsupported PMTiles compression", call. = FALSE)
  }
  uint64 <- function(offset) sum(as.integer(x[offset + 1:8]) * 256^(0:7))
  list(
    root_offset = uint64(8),
    root_size = uint64(16),
    leaf_offset = uint64(40),
    tile_offset = uint64(56)
  )
}

parse_directory <- function(x) {
  v <- parse_varints(memDecompress(x, "gzip"))
  n <- v[1]
  v <- matrix(v[-1], nrow = n)
  size <- v[, 3]

  # An offset is stored as offset + 1, or 0 if it's next to the previous entry.
  start <- cumsum(c(0, size[-n]))
  base <- cummax(ifelse(v[, 4] > 0, seq_len(n), 0))
  offset <- v[base, 4] - 1 + start - start[base]

  data.frame(id = cumsum(v[, 1]), run = v[, 2], size = size, offset = offset)
}

# Each byte has 7 bits of data, and the highest bit is set if more bytes follow.
parse_varints <- function(x) {
  x <- as.integer(x)
  last <- which(x < 128)
  n_bytes <- diff(c(0, last))
  value <- (x %% 128) * 128^(sequence(n_bytes) - 1)
  as.vector(rowsum(value, rep(seq_along(last), n_bytes), reorder = FALSE))
}

# Look up tile IDs, following leaf directories. IDs not found are filled with NA.
find_entries <- function(url, header, dir, id) {
  i <- findInterval(id, dir$id)
  i[i == 0] <- NA
  entries <- dir[i, ]
  # run is the number of tiles sharing the entry, or 0 for a leaf directory
  entries[which(entries$run > 0 & id >= entries$id + entries$run), ] <- NA

  is_leaf <- which(entries$run == 0)
  leaves <- unique(entries[is_leaf, ])
  leaf_index <- match(entries$id[is_leaf], leaves$id)
  data <- read_ranges(url, header$leaf_offset + leaves$offset, leaves$size)
  for (j in seq_along(data)) {
    k <- is_leaf[leaf_index == j]
    entries[k, ] <- find_entries(url, header, parse_directory(data[[j]]), id[k])
  }
  entries
}

# Position on the Hilbert curve, preceded by all the tiles of lower zooms
tile_id <- function(z, x, y) {
  id <- (4^z - 1) / 3
  for (s in 2^(rev(seq_len(z)) - 1)) {
    rx <- x >= s
    ry <- y >= s
    id <- id + s^2 * ifelse(rx, ifelse(ry, 2, 3), ifelse(ry, 1, 0))
    x <- x %% s
    y <- y %% s
    # rotate
    flip <- rx & !ry
    x[flip] <- s - 1 - x[flip]
    y[flip] <- s - 1 - y[flip]
    x_old <- x
    x <- ifelse(ry, x, y)
    y <- ifelse(ry, y, x_old)
  }
  id
}

# Read multiple ranges. Adjacent ranges are merged into one request.
read_ranges <- function(url, offset, size) {
  out <- vector("list", length(offset))
  o <- order(offset)
  start <- offset[o]
  end <- start + size[o]
  request <- cumsum(start > c(-1, end[-length(end)]))

  for (i in split(seq_along(o), request)) {
    from <- start[i[1]]
    data <- read_range(url, from, max(end[i]) - from)
    out[o[i]] <- lapply(i, function(j) data[(start[j] - from + 1):(end[j] - from)])
  }
  out
}

# If `optional` is TRUE, returns NULL when the file doesn't exist.
read_range <- function(url, offset, size, optional = FALSE) {
  range <- sprintf("%.0f-%.0f", offset, offset + size - 1)
  res <- curl::curl_fetch_memory(url, curl::new_handle(range = range))
  if (optional && res$status_code == 404) {
    return(NULL)
  }
  if (res$status_code != 206) {
    stop("Failed to get ", url, " (HTTP status ", res$status_code, ")", call. = FALSE)
  }
  res$content
}

# mptrhrnr

<!-- badges: start -->
[![R-CMD-check](https://github.com/yutannihilation/mptrhrnr/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/yutannihilation/mptrhrnr/actions/workflows/R-CMD-check.yaml)
[![R-universe version](https://yutannihilation.r-universe.dev/badges/mptrhrnr)](https://yutannihilation.r-universe.dev/mptrhrnr)
<!-- badges: end -->

mptrhrnr gets elevation data and imagery from
[Mapterhorn](https://mapterhorn.com/) as a plain matrix and array, mainly for
[rayshader](https://www.rayshader.com/).

It reads only the necessary parts of Mapterhorn's
[PMTiles](https://docs.protomaps.com/pmtiles/) archives with HTTP range
requests. The only dependencies are curl and webp.

## Installation

``` r
install.packages(
  "mptrhrnr",
  repos = c("https://yutannihilation.r-universe.dev", "https://cloud.r-project.org")
)
```

## Usage

``` r
library(mptrhrnr)
library(rayshader)

# Mt. Fuji: c(xmin, ymin, xmax, ymax) in longitude and latitude
dem <- mapterhorn_dem(c(138.65, 35.28, 138.81, 35.44))

# The size of a pixel in meters. A smaller value exaggerates the height.
zscale <- attr(dem, "zscale")

dem |>
  sphere_shade(texture = "imhof1", zscale = zscale) |>
  add_shadow(ray_shade(dem, zscale = zscale), 0.5) |>
  plot_3d(dem, zscale = zscale, theta = 30, phi = 30, zoom = 0.85)

render_snapshot()
```

![Mt. Fuji rendered by rayshader](man/figures/README-fuji.png)

*Elevation: [© Mapterhorn](https://mapterhorn.com/attribution/)*

Use `zoom` to change the resolution. Zoom levels up to 12 are available
worldwide, and up to 18 in
[some regions](https://mapterhorn.com/coverage/).

``` r
# The Matterhorn
matterhorn <- mapterhorn_dem(c(7.63, 45.96, 7.69, 46.00), zoom = 14)
```

### Draping imagery over the terrain

`mapterhorn_imagery()` gets the true-color imagery. With the same bounding box
and `zoom`, it covers exactly the same pixels as the elevation.

``` r
imagery <- mapterhorn_imagery(c(7.63, 45.96, 7.69, 46.00), zoom = 14)

imagery |>
  # Tell rayshader that these are sRGB colors. Otherwise, they get too bright.
  rayimage::ray_read_image(
    source_linear = FALSE, assume_colorspace = rayimage::CS_SRGB
  ) |>
  plot_3d(
    matterhorn, zscale = attr(matterhorn, "zscale"),
    theta = 140, phi = 30, zoom = 0.7
  )

render_snapshot()
```

![The Matterhorn with imagery](man/figures/README-matterhorn.png)

*Elevation and imagery: [© Mapterhorn](https://mapterhorn.com/attribution/)*

The imagery is mainly from Sentinel-2 (10 m). It is available worldwide up to
zoom 12, and up to 13 on most land within about 56 degrees of the equator. In
Switzerland, it is available up to zoom 20 (0.1 m). Some places, including Mt.
Fuji, have defects such as black or white patches.

### Coloring the terrain by land cover

Any image can be draped over the elevation. This example colors `dem` of Mt. Fuji
above with the [Satellite
Embedding V1](https://source.coop/tge-labs/aef) dataset, which describes what
each place looked like from space over a year as 64 numbers. Reducing them to
three with PCA and using these as red, green, and blue gives similar colors to
similar land cover.

``` r
library(terra)

# The file that covers Mt. Fuji in 2024. OVERVIEW_LEVEL=1 reads the 40 m version
# of the 10 m data, which is close to the resolution of `dem`.
embedding <- rast(
  "/vsicurl/https://data.source.coop/tge-labs/aef/v1/annual/2024/54N/x4rpv2farbi0ethhn-0000008192-0000008192.tiff",
  opts = "OVERVIEW_LEVEL=1"
)

# Align it with `dem`, which is in Web Mercator. This takes about a minute.
# Note that ext() takes xmin, xmax, ymin, ymax.
grid <- rast(
  project(ext(138.65, 138.81, 35.28, 35.44), "EPSG:4326", "EPSG:3857"),
  nrows = ncol(dem), ncols = nrow(dem), crs = "EPSG:3857"
)
embedding <- project(embedding, grid, method = "near")

# Convert the 8-bit integers to the original values
embedding <- (embedding / 127.5)^2 * sign(embedding)

colors <- embedding |>
  predict(prcomp(values(embedding)), index = 1:3) |>
  stretch(minq = 0.02, maxq = 0.98) |>
  as.array() / 255

colors |>
  add_shadow(lamb_shade(dem, zscale = zscale), 0.3) |>
  plot_3d(dem, zscale = zscale, theta = 30, phi = 30, zoom = 0.85)

render_snapshot()
```

![Mt. Fuji colored by Satellite Embedding](man/figures/README-fuji-embedding.png)

*Elevation: [© Mapterhorn](https://mapterhorn.com/attribution/). Colors: [The
AlphaEarth Foundations Satellite Embedding dataset](https://source.coop/tge-labs/aef)
is produced by Google and Google DeepMind
([CC-BY 4.0](https://creativecommons.org/licenses/by/4.0/)).*

For other places, change the numbers in `ext()` to the same bounding box as
`dem`, and look up the file in the
[index](https://data.source.coop/tge-labs/aef/v1/annual/aef_index.parquet).
Replace `s3://us-west-2.opendata.source.coop/` in `path` with
`/vsicurl/https://data.source.coop/`. This code works only if a single file
covers the whole bounding box without missing pixels. Also, the files are stored
upside down. terra handles this, but other tools may not.

The dataset is licensed under CC-BY 4.0 and requires the credit to Google and
Google DeepMind shown above.

### Photorealistic rendering and animation

`render_highquality()` traces the paths of light, so the terrain gets realistic
shadows. With a location and a time, it also uses the real position of the sun.
This example uses `dem` and `colors` above, and needs the rayrender and
skymodelr packages. On macOS, rayrender also needs
[XQuartz](https://www.xquartz.org/).

``` r
colors |>
  plot_3d(
    dem, zscale = zscale, theta = 30, phi = 25, zoom = 0.7,
    windowsize = c(480, 360), shadowdepth = -20
  )

render_sunlight <- function(filename, time, intensity_env = 0.035, ...) {
  render_highquality(
    filename,
    lat = 35.36, long = 138.73,
    datetime = as.POSIXct(time, tz = "Asia/Tokyo"),
    # A fine sky image keeps the brightness of the sun stable between frames
    sky_args = list(resolution = 4096, number_cores = 8),
    intensity_env = intensity_env,
    # Reduce noise
    integrator_type = "nee", clamp_value = 2,
    preview = FALSE,
    ...
  )
}

# A still image in the morning of the winter solstice, with a bit stronger light
render_sunlight(
  "fuji.png", "2024-12-21 07:50", intensity_env = 0.05,
  width = 960, height = 720, samples = 256
)

# Frames of an animation from just after sunrise to just before sunset. The
# camera circles once, coming down and closer until the middle, and then going
# back. This takes about 30 minutes on an 8-core laptop.
n <- 120
times <- seq(
  as.POSIXct("2024-12-21 07:00", tz = "Asia/Tokyo"),
  as.POSIXct("2024-12-21 16:20", tz = "Asia/Tokyo"),
  length.out = n
)
angles <- 360 * (seq_len(n) - 1) / n
height <- cos(angles * pi / 180) # from 1 to -1, and back to 1

dir.create("frames")
for (i in seq_len(n)) {
  render_camera(
    theta = 30 + angles[i],
    phi = 27.5 + 12.5 * height[i],
    zoom = 0.68 + 0.12 * height[i]
  )
  render_sunlight(sprintf("frames/fuji-%03d.png", i), times[i], samples = 64)
}
```

Then, combine the frames into an animated WebP at 20 fps with
[img2webp](https://developers.google.com/speed/webp/docs/img2webp), a command-line
tool in libwebp.

``` sh
img2webp -loop 0 -lossy -q 85 -d 50 frames/fuji-*.png -o fuji.webp
```

![Path-traced Mt. Fuji in the morning](man/figures/README-fuji-morning.png)

*Elevation: [© Mapterhorn](https://mapterhorn.com/attribution/). Colors: [The
AlphaEarth Foundations Satellite Embedding dataset](https://source.coop/tge-labs/aef)
is produced by Google and Google DeepMind
([CC-BY 4.0](https://creativecommons.org/licenses/by/4.0/)).*

![Mt. Fuji from sunrise to sunset](man/figures/README-fuji.webp)

*Elevation: [© Mapterhorn](https://mapterhorn.com/attribution/). Colors: [The
AlphaEarth Foundations Satellite Embedding dataset](https://source.coop/tge-labs/aef)
is produced by Google and Google DeepMind
([CC-BY 4.0](https://creativecommons.org/licenses/by/4.0/)).*

## Credit

**You need to credit the data sources when you publish anything made with the
data.** Mapterhorn is built from many open datasets, and many of their licenses
require attribution. The easiest way is to show the text of
`mapterhorn_credit()` on or near your work:

> © Mapterhorn (https://mapterhorn.com/attribution/)

The page has the full list of the sources. Mapterhorn doesn't add its own
license to the data, but credit to Mapterhorn itself helps the project too. See
[Mapterhorn's FAQ](https://mapterhorn.com/faq/) for the details.

The elevation data and imagery are by [Mapterhorn](https://mapterhorn.com/) and
its data sources. This package is not affiliated with Mapterhorn.

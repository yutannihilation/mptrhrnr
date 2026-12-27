# mptrhrnr

<!-- badges: start -->
[![R-CMD-check](https://github.com/yutannihilation/mptrhrnr/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/yutannihilation/mptrhrnr/actions/workflows/R-CMD-check.yaml)
<!-- badges: end -->

mptrhrnr gets elevation data from [Mapterhorn](https://mapterhorn.com/) as a
plain matrix, mainly for [rayshader](https://www.rayshader.com/).

It reads only the necessary parts of Mapterhorn's
[PMTiles](https://docs.protomaps.com/pmtiles/) archives with HTTP range
requests. The only dependencies are curl and webp.

## Installation

``` r
# install.packages("pak")
pak::pak("yutannihilation/mptrhrnr")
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

render_snapshot(title_text = mapterhorn_credit(), title_size = 20)
```

![Mt. Fuji rendered by rayshader](man/figures/README-fuji.png)

Use `zoom` to change the resolution. Zoom levels up to 12 are available
worldwide, and up to 18 in
[some regions](https://mapterhorn.com/coverage/).

``` r
# The Matterhorn
dem <- mapterhorn_dem(c(7.63, 45.96, 7.69, 46.00), zoom = 14)
```

## Credit

**You need to credit the data sources when you publish anything made with the
data.** Mapterhorn is built from many open datasets, and many of their licenses
require attribution. The easiest way is to show the text of
`mapterhorn_credit()` on or near your work:

> © Mapterhorn (https://mapterhorn.com/attribution/)

The page has the full list of the sources. Mapterhorn doesn't add its own
license to the data, but credit to Mapterhorn itself helps the project too. See
[Mapterhorn's FAQ](https://mapterhorn.com/faq/) for the details.

The elevation data is by [Mapterhorn](https://mapterhorn.com/) and its data
sources. This package is not affiliated with Mapterhorn.

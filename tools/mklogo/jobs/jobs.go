// jobs builds every BRUSK 4K logo asset from the two uploaded transparent
// PNGs (which reached us as JPEG, so transparency is rebuilt from luminance).
package main

import (
	"fmt"
	"image"
	"image/color"
	"image/draw"
	_ "image/jpeg"
	"image/png"
	"os"
)

const (
	root   = "/data/user/0/com.lora.client/files/workspace/kobani4k/"
	uWide  = "/data/user/0/com.lora.client/files/.lora/images/img_c765b5e0-bc7a-4882-a94a-7c59f51ba4ab.jpg"
	uSquare = "/data/user/0/com.lora.client/files/.lora/images/img_7eb5e65b-ed95-4fce-a1d7-ffa9f05dfdeb.jpg"
	res    = root + "android/app/src/main/res/"
)

func load(p string) *image.NRGBA {
	f, err := os.Open(p)
	if err != nil {
		fatal("open %s: %v", p, err)
	}
	defer f.Close()
	src, _, err := image.Decode(f)
	if err != nil {
		fatal("decode %s: %v", p, err)
	}
	b := src.Bounds()
	dst := image.NewNRGBA(image.Rect(0, 0, b.Dx(), b.Dy()))
	draw.Draw(dst, dst.Bounds(), src, b.Min, draw.Src)
	return dst
}

func fatal(f string, a ...interface{}) {
	fmt.Fprintf(os.Stderr, "FATAL: "+f+"\n", a...)
	os.Exit(1)
}

func luma(c color.Color) float64 {
	r, g, b, _ := c.RGBA()
	return (0.2126*float64(r) + 0.7152*float64(g) + 0.0722*float64(b)) / 65535.0
}

// toAlpha maps luminance to a straight-alpha white ramp. Writing NRGBA
// directly keeps RGB at full white: image/png stores NRGBA unpemultiplied, and
// color.NRGBA is the only value type that survives that round-trip.
func toAlpha(src *image.NRGBA, level float64) *image.NRGBA {
	b := src.Bounds()
	out := image.NewNRGBA(b)
	for y := 0; y < b.Dy(); y++ {
		for x := 0; x < b.Dx(); x++ {
			l := luma(src.NRGBAAt(x, y))
			a := (l - level) / (1.0 - level)
			if a < 0 {
				a = 0
			}
			if a > 1 {
				a = 1
			}
			out.SetNRGBA(x, y, color.NRGBA{255, 255, 255, uint8(a * 255 + 0.5)})
		}
	}
	return out
}

func content(img *image.NRGBA, th uint8) image.Rectangle {
	b := img.Bounds()
	minX, minY, maxX, maxY := b.Dx(), b.Dy(), -1, -1
	for y := 0; y < b.Dy(); y++ {
		for x := 0; x < b.Dx(); x++ {
			if img.NRGBAAt(x, y).A > th {
				if x < minX {
					minX = x
				}
				if x > maxX {
					maxX = x
				}
				if y < minY {
					minY = y
				}
				if y > maxY {
					maxY = y
				}
			}
		}
	}
	if maxX < 0 {
		return image.Rect(0, 0, 0, 0)
	}
	return image.Rect(minX, minY, maxX+1, maxY+1)
}

func crop(src *image.NRGBA, r image.Rectangle) *image.NRGBA {
	out := image.NewNRGBA(image.Rect(0, 0, r.Dx(), r.Dy()))
	for y := 0; y < r.Dy(); y++ {
		for x := 0; x < r.Dx(); x++ {
			out.Set(x, y, src.At(r.Min.X+x, r.Min.Y+y))
		}
	}
	return out
}

// fit scales the content to fit inside w x h, keeping the aspect ratio.
func fit(src *image.NRGBA, w, h int) *image.NRGBA {
	sw, sh := src.Bounds().Dx(), src.Bounds().Dy()
	scale := float64(w) / float64(sw)
	if s2 := float64(h) / float64(sh); s2 < scale {
		scale = s2
	}
	nw := int(float64(sw)*scale + 0.5)
	nh := int(float64(sh)*scale + 0.5)
	if nw < 1 {
		nw = 1
	}
	if nh < 1 {
		nh = 1
	}
	ox := (w - nw) / 2
	oy := (h - nh) / 2
	out := image.NewNRGBA(image.Rect(0, 0, w, h))
	for y := 0; y < nh; y++ {
		sy := int(float64(y) * float64(sh) / float64(nh))
		if sy >= sh {
			sy = sh - 1
		}
		for x := 0; x < nw; x++ {
			sx := int(float64(x) * float64(sw) / float64(nw))
			if sx >= sw {
				sx = sw - 1
			}
			out.Set(ox+x, oy+y, src.NRGBAAt(sx, sy))
		}
	}
	return out
}

func resize(src *image.NRGBA, w, h int) *image.NRGBA {
	sw, sh := src.Bounds().Dx(), src.Bounds().Dy()
	out := image.NewNRGBA(image.Rect(0, 0, w, h))
	for y := 0; y < h; y++ {
		sy := int(float64(y) * float64(sh) / float64(h))
		if sy >= sh {
			sy = sh - 1
		}
		for x := 0; x < w; x++ {
			sx := int(float64(x) * float64(sw) / float64(w))
			if sx >= sw {
				sx = sw - 1
			}
			out.Set(x, y, src.NRGBAAt(sx, sy))
		}
	}
	return out
}

// pad centres src in a transparent w x h canvas.
func pad(src *image.NRGBA, w, h, marginFrac int) *image.NRGBA {
	w2 := w * (100 - 2*marginFrac) / 100
	h2 := h * (100 - 2*marginFrac) / 100
	inner := fit(src, w2, h2)
	out := image.NewNRGBA(image.Rect(0, 0, w, h))
	ox := (w - inner.Bounds().Dx()) / 2
	oy := (h - inner.Bounds().Dy()) / 2
	for y := 0; y < inner.Bounds().Dy(); y++ {
		for x := 0; x < inner.Bounds().Dx(); x++ {
			out.Set(ox+x, oy+y, inner.NRGBAAt(x, y))
		}
	}
	return out
}

func save(p string, img image.Image) {
	f, err := os.Create(p)
	if err != nil {
		fatal("create %s: %v", p, err)
	}
	defer f.Close()
	if err := png.Encode(f, img); err != nil {
		fatal("encode %s: %v", p, err)
	}
	fmt.Printf("  %-58s %dx%d\n", rel(p), img.Bounds().Dx(), img.Bounds().Dy())
}

func rel(p string) string {
	if len(p) > len(root) && p[:len(root)] == root {
		return p[len(root):]
	}
	return p
}

// frame surrounds src with n transparent pixels on every side.
func frame(src *image.NRGBA, n int) *image.NRGBA {
	out := image.NewNRGBA(image.Rect(0, 0, src.Bounds().Dx()+2*n, src.Bounds().Dy()+2*n))
	for y := 0; y < src.Bounds().Dy(); y++ {
		for x := 0; x < src.Bounds().Dx(); x++ {
			out.SetNRGBA(x+n, y+n, src.NRGBAAt(x, y))
		}
	}
	return out
}

func main() {
	// ── source art ──────────────────────────────────────────────────────────
	wideDark := toAlpha(load(uWide), 0.04)
	wideBox := content(wideDark, 8)
	wide := crop(wideDark, wideBox)

	squareDark := toAlpha(load(uSquare), 0.04)
	squareBox := content(squareDark, 8)
	square := crop(squareDark, squareBox)

	fmt.Printf("wide  art: %v\n", wideBox)
	fmt.Printf("square art: %v\n", squareBox)

	// Add a hairline transparent frame around the tight crop so that scaling
	// and antialiasing inside Flutter can never shave the outer edges of the
	// first or last letter.
	wide = frame(wide, wide.Bounds().Dx()/100+4)

	// The square upload contains the B mark plus "4K"; the launcher icon wants
	// the mark alone. The B is the left ~46% of the artwork's width.
	bBox := image.Rect(0, 0, int(float64(square.Bounds().Dx())*0.46), square.Bounds().Dy())
	bMark := crop(square, bBox)
	bBox2 := content(bMark, 8)
	bMark = crop(bMark, bBox2)
	fmt.Printf("B mark: %v\n", bBox2)

	// ── Android launcher icons ──────────────────────────────────────────────
	// Legacy square icons: black background, white mark.
	type dens struct {
		dir  string
		size int
	}
	mipmap := []dens{
		{"mipmap-mdpi", 48},
		{"mipmap-hdpi", 72},
		{"mipmap-xhdpi", 96},
		{"mipmap-xxhdpi", 144},
		{"mipmap-xxxhdpi", 192},
	}
	for _, d := range mipmap {
		// black plate + white "B 4K" lockup inset ~14%
		mark := pad(square, d.size, d.size, 14)
		for y := 0; y < mark.Bounds().Dy(); y++ {
			for x := 0; x < mark.Bounds().Dx(); x++ {
				if mark.NRGBAAt(x, y).A > 0 {
					mark.SetNRGBA(x, y, color.NRGBA{255, 255, 255, 255})
				} else {
					mark.SetNRGBA(x, y, color.NRGBA{0, 0, 0, 255})
				}
			}
		}
		save(res+d.dir+"/ic_launcher.png", mark)
	}

	// Adaptive foreground: the full "B 4K" lockup from the square upload.
	// ic_launcher.xml already insets this drawable by 16%, so only a small
	// extra margin is applied here — padding twice made the mark tiny.
	foreground := []dens{
		{"drawable-mdpi", 108},
		{"drawable-hdpi", 162},
		{"drawable-xhdpi", 216},
		{"drawable-xxhdpi", 324},
		{"drawable-xxxhdpi", 432},
	}
	for _, d := range foreground {
		// direct white, no black plate
		mark := pad(square, d.size, d.size, 4)
		save(res+d.dir+"/ic_launcher_foreground.png", mark)
	}

	// Notification status icon: monochrome white B (one glyph reads better
	// than the full lockup at 24 dp).
	status := []dens{
		{"drawable-mdpi", 24},
		{"drawable-hdpi", 36},
		{"drawable-xhdpi", 48},
		{"drawable-xxhdpi", 72},
		{"drawable-xxxhdpi", 96},
	}
	for _, d := range status {
		save(res+d.dir+"/ic_stat_logo.png", pad(bMark, d.size, d.size, 8))
	}

	// Splash logo + onboarding logo (app_logo.png / assets/images/logo.png).
	save(res+"drawable/app_logo.png", pad(square, 360, 360, 10))
	save(root+"assets/images/logo.png", pad(square, 360, 360, 10))

	// Top-centre dashboard wordmark: the wide BRUSK 4K lockup, tightly cropped
	// so its pixel aspect ratio matches the box the widget reserves for it.
	wmW := 1600
	wmH := int(float64(wmW)*float64(wide.Bounds().Dy())/float64(wide.Bounds().Dx()) + 0.5)
	save(root+"assets/images/brusk_wordmark.png", resize(wide, wmW, wmH))
	fmt.Printf("wordmark aspect: %d/%d = %.4f\n", wmW, wmH, float64(wmW)/float64(wmH))
	// App icon source used by flutter_launcher_icons (square artwork).
	save(root+"assets/images/brusk_app_icon.png", pad(square, 1024, 1024, 10))

	fmt.Println("done")
}

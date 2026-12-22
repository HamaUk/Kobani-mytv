// web rebuilds the Capacitor companion app's launcher icons from the same
// BRUSK 4K artwork, so both Android shells show one brand.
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
	root  = "/data/user/0/com.lora.client/files/workspace/kobani4k/"
	appIc = root + "assets/images/brusk_app_icon.png"
	outDir = root + "standalone_web/android/app/src/main/res/"
)

func load(p string) *image.NRGBA {
	f, err := os.Open(p)
	if err != nil {
		fmt.Println("open", err)
		os.Exit(1)
	}
	defer f.Close()
	src, _, err := image.Decode(f)
	if err != nil {
		fmt.Println("decode", err)
		os.Exit(1)
	}
	b := src.Bounds()
	d := image.NewNRGBA(image.Rect(0, 0, b.Dx(), b.Dy()))
	draw.Draw(d, d.Bounds(), src, b.Min, draw.Src)
	return d
}

// fitIn scales src into w x h keeping the aspect ratio, on a transparent canvas.
func fitIn(src *image.NRGBA, w, h int) *image.NRGBA {
	out := image.NewNRGBA(image.Rect(0, 0, w, h))
	sw, sh := src.Bounds().Dx(), src.Bounds().Dy()
	scale := float64(w) / float64(sw)
	if s2 := float64(h) / float64(sh); s2 < scale {
		scale = s2
	}
	nw := int(float64(sw)*scale + 0.5)
	nh := int(float64(sh)*scale + 0.5)
	ox := (w - nw) / 2
	oy := (h - nh) / 2
	for y := 0; y < nh; y++ {
		sy := y * sh / nh
		for x := 0; x < nw; x++ {
			sx := x * sw / nw
			out.SetNRGBA(ox+x, oy+y, src.NRGBAAt(sx, sy))
		}
	}
	return out
}

// plate draws the artwork on an opaque black square.
func plate(src *image.NRGBA, n int) *image.NRGBA {
	out := fitIn(src, n, n)
	for y := 0; y < n; y++ {
		for x := 0; x < n; x++ {
			c := out.NRGBAAt(x, y)
			a := float64(c.A) / 255
			v := uint8(255*a + 0.5)
			out.SetNRGBA(x, y, color.NRGBA{v, v, v, 255})
		}
	}
	return out
}

func save(p string, img image.Image) {
	f, err := os.Create(p)
	if err != nil {
		fmt.Println("create", err)
		os.Exit(1)
	}
	defer f.Close()
	if err := png.Encode(f, img); err != nil {
		fmt.Println("encode", err)
		os.Exit(1)
	}
	fmt.Printf("  %-56s %dx%d\n", p[len(root):], img.Bounds().Dx(), img.Bounds().Dy())
}

func main() {
	src := load(appIc)
	// The artwork already carries its own ~10% transparent margin, so scaling
	// it to the full canvas keeps the lockup inside the safe circle.
	dens := []struct {
		dir  string
		size int
	}{
		{"mipmap-mdpi", 48},
		{"mipmap-hdpi", 72},
		{"mipmap-xhdpi", 96},
		{"mipmap-xxhdpi", 144},
		{"mipmap-xxxhdpi", 192},
	}
	for _, d := range dens {
		save(outDir+d.dir+"/ic_launcher.png", plate(src, d.size))
		save(outDir+d.dir+"/ic_launcher_round.png", plate(src, d.size))
	}
	fg := []struct {
		dir  string
		size int
	}{
		{"mipmap-mdpi", 108},
		{"mipmap-hdpi", 162},
		{"mipmap-xhdpi", 216},
		{"mipmap-xxhdpi", 324},
		{"mipmap-xxxhdpi", 432},
	}
	for _, d := range fg {
		save(outDir+d.dir+"/ic_launcher_foreground.png", fitIn(src, d.size, d.size))
	}
	fmt.Println("web icons done")
}

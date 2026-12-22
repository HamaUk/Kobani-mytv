// ios rebuilds every iOS AppIcon PNG from the BRUSK 4K artwork.
// iOS icons must be fully opaque, so the white lockup is drawn over black.
package main

import (
	"fmt"
	"image"
	"image/color"
	"image/draw"
	_ "image/jpeg"
	"image/png"
	"os"
	"path/filepath"
	"strings"
)

const (
	root  = "/data/user/0/com.lora.client/files/workspace/kobani4k/"
	appIc = root + "assets/images/brusk_app_icon.png"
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

// opaqueSquare scales the artwork into an opaque black square of size n.
func opaqueSquare(src *image.NRGBA, n int) *image.NRGBA {
	out := image.NewNRGBA(image.Rect(0, 0, n, n))
	sw, sh := src.Bounds().Dx(), src.Bounds().Dy()
	scale := float64(n) / float64(sw)
	if s2 := float64(n) / float64(sh); s2 < scale {
		scale = s2
	}
	nw := int(float64(sw)*scale + 0.5)
	nh := int(float64(sh)*scale + 0.5)
	ox := (n - nw) / 2
	oy := (n - nh) / 2
	for y := 0; y < n; y++ {
		for x := 0; x < n; x++ {
			out.SetNRGBA(x, y, color.NRGBA{0, 0, 0, 255})
		}
	}
	for y := 0; y < nh; y++ {
		sy := y * sh / nh
		for x := 0; x < nw; x++ {
			sx := x * sw / nw
			c := src.NRGBAAt(sx, sy)
			a := float64(c.A) / 255
			v := uint8(255*a + 0.5)
			out.SetNRGBA(ox+x, oy+y, color.NRGBA{v, v, v, 255})
		}
	}
	return out
}

func main() {
	src := load(appIc)
	dir := root + "ios/Runner/Assets.xcassets/AppIcon.appiconset/"
	sizes := []struct {
		name string
		px   int
	}{
		{"Icon-App-20x20@1x.png", 20},
		{"Icon-App-20x20@2x.png", 40},
		{"Icon-App-20x20@3x.png", 60},
		{"Icon-App-29x29@1x.png", 29},
		{"Icon-App-29x29@2x.png", 58},
		{"Icon-App-29x29@3x.png", 87},
		{"Icon-App-40x40@1x.png", 40},
		{"Icon-App-40x40@2x.png", 80},
		{"Icon-App-40x40@3x.png", 120},
		{"Icon-App-50x50@1x.png", 50},
		{"Icon-App-50x50@2x.png", 100},
		{"Icon-App-57x57@1x.png", 57},
		{"Icon-App-57x57@2x.png", 114},
		{"Icon-App-60x60@2x.png", 120},
		{"Icon-App-60x60@3x.png", 180},
		{"Icon-App-72x72@1x.png", 72},
		{"Icon-App-72x72@2x.png", 144},
		{"Icon-App-76x76@1x.png", 76},
		{"Icon-App-76x76@2x.png", 152},
		{"Icon-App-83.5x83.5@2x.png", 167},
		{"Icon-App-1024x1024@1x.png", 1024},
	}
	for _, s := range sizes {
		img := opaqueSquare(src, s.px)
		p := filepath.Join(dir, s.name)
		f, err := os.Create(p)
		if err != nil {
			fmt.Println("create", p, err)
			os.Exit(1)
		}
		if err := png.Encode(f, img); err != nil {
			fmt.Println("encode", p, err)
			os.Exit(1)
		}
		f.Close()
		fmt.Printf("  %-32s %dx%d\n", strings.TrimPrefix(p, root), s.px, s.px)
	}
	fmt.Println("ios icons done")
}

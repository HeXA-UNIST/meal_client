// Go 표준 라이브러리만 사용해 PNG 파일들의 알파 채널을 제거하고
// 24-bit RGB(color_type=2) PNG로 병렬 원자적 변환한다.
package main

import (
	"fmt"
	"image"
	"image/png"
	"os"
	"runtime"
	"sync"
)

func toOpaqueRGBA(src image.Image) *image.RGBA {
	bounds := src.Bounds()
	w, h := bounds.Dx(), bounds.Dy()
	dst := image.NewRGBA(image.Rect(0, 0, w, h))

	switch img := src.(type) {
	case *image.NRGBA:
		// 비-프리멀티플라이드 원값 R/G/B를 그대로 복사해 Python 변환과 픽셀을 일치시킨다.
		for y := 0; y < h; y++ {
			srcOff := y * img.Stride
			dstOff := y * dst.Stride
			for x := 0; x < w; x++ {
				dst.Pix[dstOff] = img.Pix[srcOff]
				dst.Pix[dstOff+1] = img.Pix[srcOff+1]
				dst.Pix[dstOff+2] = img.Pix[srcOff+2]
				dst.Pix[dstOff+3] = 255
				srcOff += 4
				dstOff += 4
			}
		}
	case *image.RGBA:
		for y := 0; y < h; y++ {
			srcOff := y * img.Stride
			dstOff := y * dst.Stride
			for x := 0; x < w; x++ {
				dst.Pix[dstOff] = img.Pix[srcOff]
				dst.Pix[dstOff+1] = img.Pix[srcOff+1]
				dst.Pix[dstOff+2] = img.Pix[srcOff+2]
				dst.Pix[dstOff+3] = 255
				srcOff += 4
				dstOff += 4
			}
		}
	default:
		for y := 0; y < h; y++ {
			dstOff := y * dst.Stride
			for x := 0; x < w; x++ {
				r, g, b, _ := src.At(bounds.Min.X+x, bounds.Min.Y+y).RGBA()
				dst.Pix[dstOff] = uint8(r >> 8)
				dst.Pix[dstOff+1] = uint8(g >> 8)
				dst.Pix[dstOff+2] = uint8(b >> 8)
				dst.Pix[dstOff+3] = 255
				dstOff += 4
			}
		}
	}
	return dst
}

func convertFile(path string) error {
	f, err := os.Open(path)
	if err != nil {
		return fmt.Errorf("열기 실패 (%s): %w", path, err)
	}
	img, err := png.Decode(f)
	closeErr := f.Close()
	if err != nil {
		return fmt.Errorf("디코딩 실패 (%s): %w", path, err)
	}
	if closeErr != nil {
		return fmt.Errorf("닫기 실패 (%s): %w", path, closeErr)
	}

	dst := toOpaqueRGBA(img)
	tmpPath := fmt.Sprintf("%s.tmp.%d", path, os.Getpid())
	out, err := os.Create(tmpPath)
	if err != nil {
		return fmt.Errorf("임시 파일 생성 실패 (%s): %w", tmpPath, err)
	}

	enc := png.Encoder{CompressionLevel: png.DefaultCompression}
	if err := enc.Encode(out, dst); err != nil {
		_ = out.Close()
		_ = os.Remove(tmpPath)
		return fmt.Errorf("인코딩 실패 (%s): %w", path, err)
	}
	if err := out.Close(); err != nil {
		_ = os.Remove(tmpPath)
		return fmt.Errorf("임시 파일 닫기 실패 (%s): %w", tmpPath, err)
	}
	if err := os.Rename(tmpPath, path); err != nil {
		_ = os.Remove(tmpPath)
		return fmt.Errorf("원자적 교체 실패 (%s): %w", path, err)
	}
	return nil
}

func main() {
	paths := os.Args[1:]
	if len(paths) == 0 {
		fmt.Fprintln(os.Stderr, "사용법: strip_alpha <png_path>...")
		os.Exit(2)
	}

	workers := runtime.NumCPU()
	if workers < 1 {
		workers = 1
	}
	if workers > len(paths) {
		workers = len(paths)
	}

	jobs := make(chan string, len(paths))
	for _, p := range paths {
		jobs <- p
	}
	close(jobs)

	var (
		wg   sync.WaitGroup
		mu   sync.Mutex
		errs []error
	)
	for i := 0; i < workers; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for p := range jobs {
				if err := convertFile(p); err != nil {
					mu.Lock()
					errs = append(errs, err)
					mu.Unlock()
				}
			}
		}()
	}
	wg.Wait()

	if len(errs) > 0 {
		for _, err := range errs {
			fmt.Fprintln(os.Stderr, err)
		}
		os.Exit(1)
	}
}

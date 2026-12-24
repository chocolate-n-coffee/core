#+build darwin
#+vet !unused-imports
package cnc_ui

import "core:testing"
import app "cnc:application"
import sdl "vendor:sdl3"
import CG "core:sys/darwin/CoreGraphics"

when #config(CNC_GPU_SMOKE,false) {
	@(test)
	light_pixels_and_gpu_promotion :: proc(t: ^testing.T) {
		if !testing.expect(t,sdl.Init(sdl.INIT_VIDEO)) { return }
		defer sdl.Quit()
		window := sdl.CreateWindow("CNC adaptive canvas",320,160,sdl.WINDOW_HIGH_PIXEL_DENSITY)
		if !testing.expect(t,window!=nil) { return }
		defer sdl.DestroyWindow(window)
		host := Surface{window=window,app={gpu=true,adaptive=true,frame=proc(_:rawptr,c:^Canvas,r:Rect){
			fill(c,r,rgb(180,50,12))
			set_clip(c,{0,0,80,60})
			text(c,"Café",5,4,18,rgb(255,255,255))
			clear_clip(c)
		}}}
		if !testing.expect(t,init_surface_gpu(&host)) { return }
		defer destroy_canvas(&host.canvas)
		defer destroy_light(&host)
		present_surface(&host)
		if !testing.expect(t,host.light.layer!=nil && host.canvas.gpu.device==nil) { return }
		testing.expect(t,snapshot_current(&host))
		request_redraw(&host)
		testing.expect(t,!snapshot_current(&host))
		image := cast(CG.ImageRef)host.light.layer->contents()
		if !testing.expect(t,image!=nil) { return }
		w,h := CG.ImageGetWidth(image),CG.ImageGetHeight(image)
		buffer := make([][4]byte,int(w*h))
		defer delete(buffer)
		space := CG.ColorSpaceCreateDeviceRGB()
		defer CG.ColorSpaceRelease(space)
		output := CG.BitmapContextCreate(raw_data(buffer),w,h,8,4*w,space,CG.BitmapInfo(CG.ImageAlphaInfo.PremultipliedLast))
		if !testing.expect(t,output!=nil) { return }
		defer CG.ContextRelease(output)
		CG.ContextDrawImage(output,{{0,0},{f64(w),f64(h)}},image)
		testing.expect(t,buffer[len(buffer)-1]=={180,50,12,255})
		bright := 0
		for px in buffer { if px[2]>100 { bright+=1 } }
		testing.expect(t,bright>20)
		for _ in 0..<4 { _ = app.record_redraw(&host.light.burst, ticks_ms()) }
		present_surface(&host)
		testing.expect(t,host.light.layer==nil && host.canvas.gpu.device!=nil)
		testing.expect(t,host.canvas.gpu.text_engines[0]!=nil)
	}
}

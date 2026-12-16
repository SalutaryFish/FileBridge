func fb_linux_boot(_ r: UnsafePointer<CChar>!, _ s: UnsafePointer<CChar>!, _ a: UnsafePointer<CChar>!, _ n: Int, _ e: UnsafePointer<CChar>!) -> Int32 { 0 }
func fb_linux_set_callbacks(_ r: (@convention(c) () -> Void)!, _ s: (@convention(c) (Int32) -> Void)!) {}
func fb_linux_read(_ b: UnsafeMutableRawPointer!, _ n: Int) -> Int { 0 }
func fb_linux_write(_ b: UnsafeRawPointer!, _ n: Int) {}
func fb_linux_resize(_ c: Int32, _ r: Int32) {}
func fb_linux_log_open(_ p: UnsafePointer<CChar>!) {}

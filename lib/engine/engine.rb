# frozen_string_literal: true

GAME_DIR = File.expand_path(File.dirname($PROGRAM_NAME))
ENGINE_DIR = File.expand_path(File.dirname(__FILE__))

module Engine
  def self.start(close_key: Input::KEY_ESCAPE, debug_key: nil, fullscreen_key: nil, opengl_version: nil, &first_frame_block)
    Engine::AutoLoader.load
    return if ENV["BUILDING"] == "true"

    Window.opengl_version = opengl_version if opengl_version
    Input.close_key = close_key
    Input.debug_key = debug_key
    Input.fullscreen_key = fullscreen_key

    open_window
    main_game_loop(&first_frame_block)
    terminate
  end

  def self.engine_started?
    @engine_started
  end

  def self.open_window
    @old_time = Time.now
    @time = Time.now

    Window.create_window
    GLFW.MakeContextCurrent(Window.window)
    Engine::GL.InitGLEW

    Input.init
    Rendering::GpuTimer.enable if ENV['GPU_PROFILE']

    set_opengl_blend_mode
    @engine_started = true
    Engine::GL.ClearColor(0.0, 0.0, 0.0, 1.0)

    Engine::GL.Enable(Engine::GL::CULL_FACE)
    Engine::GL.CullFace(Engine::GL::BACK)

    GLFW.SwapInterval(OS.mac? ? 0 : 1)
  end

  def self.main_game_loop(&first_frame_block)
    @game_stopped = false
    @old_time = Time.now
    @time = Time.now
    @fps = 0
    Window.get_framebuffer_size
    Engine::GL.Clear(Engine::GL::COLOR_BUFFER_BIT | Engine::GL::DEPTH_BUFFER_BIT)

    until GLFW.WindowShouldClose(Window.window) == GLFW::TRUE || @game_stopped
      if first_frame_block
        first_frame_block.call
        first_frame_block = nil
      end

      @old_time = @time || Time.now
      @time = Time.now
      delta_time = @time - @old_time

      print_fps(delta_time)
      Physics.step(delta_time)
      GameObject.update_all(delta_time)

      @swap_buffers_promise.wait! if @swap_buffers_promise

      Rendering::RenderPipeline.draw unless @game_stopped

      if Screenshoter.scheduled_screenshot
        Screenshoter.take_screenshot
      end

      Window.get_framebuffer_size

      if OS.mac?
        # Async swap keeps the main thread free while waiting on the display link
        @swap_buffers_promise = Concurrent::Promise.new do
          GLFW.SwapBuffers(Window.window)
        end
        @swap_buffers_promise.execute
      else
        # GLX requires SwapBuffers on the thread owning the context, so
        # Windows and Linux swap synchronously
        GLFW.SwapBuffers(Window.window)
      end

      Engine::Input.update_key_states
      GLFW.PollEvents
    end
  end

  def self.fps
    @fps
  end

  def self.close
    GameObject.destroy_all
    Component.erase_destroyed_components
    GameObject.erase_destroyed_objects
    Physics.reset!
    GLFW.SetWindowShouldClose(Window.window, 1)
  end

  def self.stop_game
    @game_stopped = true
    @swap_buffers_promise.wait! if @swap_buffers_promise && !@swap_buffers_promise.complete?
    GameObject.destroy_all
    Component.erase_destroyed_components
    GameObject.erase_destroyed_objects
    Physics.reset!
  end

  private

  def self.terminate
    GLFW.DestroyWindow(Window.window)
    GLFW.Terminate
  end

  def self.print_fps(delta_time)
    @time_since_last_fps_print = (@time_since_last_fps_print || 0) + delta_time
    @frame = (@frame || 0) + 1
    if @time_since_last_fps_print > 1
      @fps = @frame / @time_since_last_fps_print
      puts "FPS: #{@fps}"
      @time_since_last_fps_print = 0
      @frame = 0
    end
  end

  def self.set_opengl_blend_mode
    Engine::GL.Enable(Engine::GL::BLEND)
    Engine::GL.BlendFunc(Engine::GL::SRC_ALPHA, Engine::GL::ONE_MINUS_SRC_ALPHA)
  end
end

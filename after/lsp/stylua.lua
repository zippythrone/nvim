return {
  init_options = {
    respect_editor_formatting_options = true,
  },
  before_init = function(params, config)
    -- StyLua's root markers are formatter configs; let those settings win.
    if config.root_dir then
      params.initializationOptions.respect_editor_formatting_options = false
    end
  end,
}

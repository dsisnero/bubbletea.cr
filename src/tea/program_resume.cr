module Tea
  # ProgramResume is a Program Resume Protocol (OSC 7577) report: the command
  # that brings the program back after the terminal restarts, with the state it
  # should resume from. Set it on `View#program_resume`.
  #
  # Types and encoding come from the `ansi` shard. Support depends on the
  # terminal: one that supports the protocol sets the `OSC7577_TOKEN`
  # environment variable (see `EnvMsg` and `Ansi::ProgramResumeTokenEnv`), and
  # nothing is reported without it.
  #
  # See: https://www.superlogical.com/rex/docs/build/program-resume
  alias ProgramResume = Ansi::ProgramResume
end

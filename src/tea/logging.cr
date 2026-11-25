# Logging for Tea v2-exp
# Ported from Go logging.go
# Provides file-based logging for debugging

module Tea
  # FileLogger writes program diagnostics to an IO, the analogue of Go's
  # `log.New(f, "bubbletea: ", ...)` that TEA_TRACE installs. A write after the
  # file is closed must not take the program down.
  class FileLogger
    include Ultraviolet::Logger

    getter io : IO

    def initialize(@io : IO, @prefix : String = "")
    end

    def printf(format : String, *args) : Nil
      @io.puts(@prefix + sprintf(format, *args).chomp)
      @io.flush
    rescue
      # The trace file is closed when the run ends; later writes are dropped.
    end
  end

  # LogOptionsSetter mirrors Go's logging abstraction.
  module LogOptionsSetter
    # Go-parity setters required by the upstream `LogOptionsSetter` contract.
    # ameba:disable Naming/AccessorMethodName
    abstract def set_output(output : IO) : Nil
    # ameba:disable Naming/AccessorMethodName
    abstract def set_prefix(prefix : String) : Nil

    # Crystal-idiomatic aliases for builder-style configuration:
    #
    #   logger.output = file
    #   logger.prefix = "debug "
    def output=(output : IO) : Nil
      set_output(output)
    end

    def prefix=(prefix : String) : Nil
      set_prefix(prefix)
    end
  end

  # LogToFile sets up logging to a file with the given path and prefix.
  # This is helpful since the TUI occupies the terminal.
  # If the file doesn't exist, it will be created.
  #
  # Don't forget to close the file when you're done:
  #
  #   file = Tea.log_to_file("debug.log", "debug")
  #   # ... use program ...
  #   file.close
  #
  # Returns the file handle or raises on error.
  def self.log_to_file(path : String, prefix : String) : File
    file = File.open(path, "a")

    # Go's LogToFile also points the process-wide logger at this file
    # (`log.SetOutput`) and applies `prefix` (`log.SetPrefix`, adding a trailing
    # space when needed). Crystal has no settable global logger, so callers who
    # need configured logging use `log_to_file_with` with a `LogOptionsSetter`.
    # See Known Divergences in plans/parity.md.

    file
  rescue ex
    raise Exception.new("error opening file for logging: #{ex}")
  end

  # LogToFileWith does allows to call LogToFile with a custom LogOptionsSetter.
  def self.log_to_file_with(path : String, prefix : String, logger : LogOptionsSetter) : File
    file = File.open(path, "a")
    logger.output = file

    # Add a space after the prefix unless it already ends in whitespace. Go
    # decodes the last *rune* here: looking at the last byte misreads
    # multi-byte whitespace such as U+3000 and appends a second space.
    final_prefix = prefix
    if final_prefix.size > 0 && !final_prefix[-1].whitespace?
      final_prefix += " "
    end
    logger.prefix = final_prefix

    file
  rescue ex
    raise Exception.new("error opening file for logging: #{ex}")
  end

  # Block-based helper for local custom setup.
  def self.log_to_file_with(path : String, prefix : String, &block : File -> Nil) : File
    file = File.open(path, "a")
    block.call(file)
    file
  rescue ex
    raise Exception.new("error opening file for logging: #{ex}")
  end
end

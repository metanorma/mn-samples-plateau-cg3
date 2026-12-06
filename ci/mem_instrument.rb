# frozen_string_literal: true

# Process memory profile of one Metanorma compile, loaded with ruby -r.
# One line per phase change and one per sample interval goes to the file
# named by MEMPROFILE_LOG (default memory-profile.log):
#   MEMPROFILE <utc time> rss=<MB> phase=<label> [note] [sample]
# Labels come from wrapping the conversion's entry points; the wraps only
# record, they never change what the wrapped method returns.

require "metanorma-standoc"

module MemProfile
  @mutex = Mutex.new
  @phase = "boot"
  @log = File.open(ENV.fetch("MEMPROFILE_LOG", "memory-profile.log"), "w")
  @log.sync = true

  class << self
    def rss_mb
      File.read("/proc/self/status")[/VmRSS:\s+(\d+)/, 1].to_i / 1024
    rescue StandardError
      -1
    end

    def record(phase, note = nil)
      @mutex.synchronize do
        @phase = phase
        @log.puts "MEMPROFILE #{Time.now.utc.iso8601} rss=#{rss_mb}MB phase=#{phase}#{note ? " #{note}" : ""}"
      end
    rescue StandardError
      nil
    end

    def sample
      @mutex.synchronize do
        @log.puts "MEMPROFILE #{Time.now.utc.iso8601} rss=#{rss_mb}MB phase=#{@phase} sample"
      end
    rescue StandardError
      nil
    end
  end
end

module MemProfileConverter
  def document1(node)
    MemProfile.record("converter: document1 begins")
    super
  ensure
    MemProfile.record("converter: document1 ends")
  end

  def init(node)
    MemProfile.record("converter: init")
    super
  ensure
    MemProfile.record("converter: init done")
  end

  def makexml(node)
    MemProfile.record("makexml: semantic stage begins")
    super
  ensure
    MemProfile.record("makexml: semantic stage ends, validation included")
  end

  def makexml1(node)
    MemProfile.record("makexml1: front and body built as strings")
    super
  ensure
    MemProfile.record("makexml1: ends, whole document is one string")
  end

  def textcleanup(result)
    MemProfile.record("makexml1 textcleanup: join",
                      "parts=#{result.size} bytes=#{result.sum(&:bytesize)}")
    super
  ensure
    MemProfile.record("makexml1 textcleanup: joined")
  end

  def insert_xml_cr(doc)
    MemProfile.record("makexml1 insert_xml_cr: three regex passes", "bytes=#{doc.bytesize}")
    super
  ensure
    MemProfile.record("makexml1 insert_xml_cr: done")
  end

  def cleanup(result)
    MemProfile.record("cleanup: parse the string into the tree", "bytes=#{result.bytesize}")
    super
  ensure
    MemProfile.record("cleanup: passes done")
  end

  def to_xml(xml)
    MemProfile.record("to_xml: serialize the cleaned tree")
    super
  ensure
    MemProfile.record("to_xml: serialized")
  end

  def release_lutaml_caches
    MemProfile.record("release_lutaml_caches")
    super
  ensure
    MemProfile.record("release_lutaml_caches: done")
  end

  def outputs(node, xml)
    MemProfile.record("outputs: write files and later stages")
    super
  ensure
    MemProfile.record("outputs: done")
  end
end
Metanorma::Standoc::Converter.prepend(MemProfileConverter)

module MemProfileCleanup
  def cleanup(xmldoc)
    MemProfile.record("cleanup: 70 passes begin")
    super
  ensure
    MemProfile.record("cleanup: 70 passes done")
  end
end
Metanorma::Standoc::Cleanup.prepend(MemProfileCleanup)

module MemProfileValidate
  def content_validate(doc)
    MemProfile.record("validate: content rules")
    super
  ensure
    MemProfile.record("validate: content rules done")
  end

  def schema_validate(doc, schema)
    MemProfile.record("validate: schema")
    super
  ensure
    MemProfile.record("validate: schema done")
  end
end
Metanorma::Standoc::Validate.prepend(MemProfileValidate)

MemProfile.record("instrument loaded")
mem_profile_sampler = Thread.new do
  loop do
    sleep(1)
    MemProfile.sample
  end
end
mem_profile_sampler.report_on_exception = false

# frozen_string_literal: true

module Proven
  # Everything the app has stored at one moment: every row of every table of every
  # database, plus the id counters.
  #
  # Two snapshots are the same state exactly when their keys are equal. The key is
  # the full content, not a digest, so two different states can never be mistaken
  # for one another.
  class Snapshot
    # One database's content. +tables+ maps a table name to its rows; every row
    # starts with the row's physical id (see Store::Sqlite), followed by the column
    # values in column order. +header+ holds the numbers an app can keep in the
    # file's header. +exact+ is the whole content as one string, in which values
    # that Ruby calls equal but SQLite does not (text and blob, 0.0 and -0.0, 1 and
    # 1.0) stay different; +parts+ is the same for each table on its own, and
    # +profiles+ is each table with its times taken out (see Timeline).
    Image = Struct.new(:tables, :sequences, :header, :exact, :parts, :profiles)

    attr_reader :images, :key

    def initialize(images)
      @images = images.freeze
      @key = Marshal.dump(images.map(&:exact)).freeze
    end

    def ==(other)
      other.is_a?(Snapshot) && key == other.key
    end
    alias eql? ==

    def hash
      key.hash
    end

    # Every table's rows with their times taken out, across all databases.
    def profiles
      @profiles ||= images.flat_map { |image| image.profiles.values }.freeze
    end

    # { "accounts" => 2, ... } for the tables that hold at least one row.
    def row_counts
      images.each_with_object({}) do |image, counts|
        image.tables.each { |name, rows| counts[name] = rows.size unless rows.empty? }
      end
    end
  end
end

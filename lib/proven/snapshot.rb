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
    # values in column order.
    Image = Struct.new(:tables, :sequences)

    attr_reader :images, :key

    def initialize(images)
      @images = images.freeze
      @key = Marshal.dump(images.map { |image| [image.tables, image.sequences] }).freeze
    end

    def ==(other)
      other.is_a?(Snapshot) && key == other.key
    end
    alias eql? ==

    def hash
      key.hash
    end

    # { "accounts" => 2, ... } for the tables that hold at least one row.
    def row_counts
      images.each_with_object({}) do |image, counts|
        image.tables.each { |name, rows| counts[name] = rows.size unless rows.empty? }
      end
    end
  end
end

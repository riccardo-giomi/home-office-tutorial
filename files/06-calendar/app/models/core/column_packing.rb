# Puts overlapping entries side by side: sorted by start, each entry takes the first column
# that is free (the greedy answer to interval graph coloring). A cluster is a run of entries that
# overlap one another in a chain, and shares one column count. Entries are drawn at least
# MIN_MINUTES tall, and packed as drawn.
module Core::ColumnPacking
  MIN_MINUTES = 30
  MAX_COLUMNS = 4

  Placement = Struct.new(:entry, :from, :to, :column, :columns, :cluster)
  Result = Struct.new(:placements, :overflow)
  Cluster = Struct.new(:members, :latest_end)

  def self.call(entries)
    placements = entries.each_with_index
      .map { |entry, index| [Placement.new(entry, entry.from, [entry.to, entry.from + MIN_MINUTES].max), index] }
      .sort_by { |placement, index| [placement.from, -placement.to, index] }
      .map(&:first)

    overflow = []
    placed = clusters(placements).flat_map.with_index { |cluster, number| place(cluster, number, overflow) }
    Result.new(placed, overflow.sort_by { |entry| [entry.from, entry.to] })
  end

  def self.clusters(placements)
    placements.each_with_object([]) do |placement, clusters|
      if clusters.any? && placement.from < clusters.last.latest_end
        clusters.last.members << placement
        clusters.last.latest_end = [clusters.last.latest_end, placement.to].max
      else
        clusters << Cluster.new([placement], placement.to)
      end
    end.map(&:members)
  end

  def self.place(cluster, number, overflow)
    ends = []
    kept = cluster.filter_map do |placement|
      column = ends.index { |ended| ended <= placement.from } || ends.size
      if column >= MAX_COLUMNS
        overflow << placement.entry
        next
      end
      ends[column] = placement.to
      placement.column = column
      placement.cluster = number
      placement
    end
    kept.each { |placement| placement.columns = ends.size }
  end

  private_class_method :clusters, :place
end

class Planner::Task < Planner::Item
  include Planner::Timed
  include Planner::AlwaysDone

  def self.listing_page = :schedule
end

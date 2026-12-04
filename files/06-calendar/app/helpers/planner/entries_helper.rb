# Turns events into the plain hashes the Core::UI entry components draw, for every page that lists them
module Planner::EntriesHelper
  # Built once per request: the views ask for it in more than one place. Sorted by the wall clock of each
  # event's own zone (the query orders by instant, which differs when two events were made in two zones).
  def calendar_entries_by_day(events_by_day)
    @calendar_entries_by_day ||= events_by_day.transform_values { |events| events.map { |event| entry_attributes(event) }.each_with_index.sort_by { |entry, index| [entry[:from] || -1, entry[:to] || -1, index] }.map(&:first) }
  end

  def entry_attributes(event)
    {
      title: event.title, href: planner_event_path(event, back: request.fullpath), done: event.done?, link_data: {turbo_frame: Planner::EventDialog::FRAME_ID},
      starts_at: event.starts_at, ends_at: event.ends_at, time_zone: event.time_zone,
      from: clock_minutes(event.start_time), to: clock_minutes(event.end_time),
      check: (completion_check(event) if event.tracks_done?)
    }
  end

  def completion_check(event)
    form_with url: planner_event_completion_path(event), method: :patch, data: {controller: "auto-submit"} do
      render Core::UI::CheckboxComponent.new(name: "done", checked: event.done?, label: t("planner.calendars.show.done_label", title: event.title),
        id: "done_event_#{event.id}", data: {action: "auto-submit#submit"})
    end
  end

  private

  def clock_minutes(clock) = clock && (clock[0, 2].to_i * 60) + clock[3, 2].to_i
end

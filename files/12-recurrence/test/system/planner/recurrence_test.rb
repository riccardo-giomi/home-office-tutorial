require "test_helper"
require "application_system_test_case"

class Planner::RecurrenceSystemTest < ApplicationSystemTestCase
  let(:admin) { users(:admin) }
  let(:series) do
    Planner::Series.create!(user: admin, title: "Gym", notes: "Bring a towel", starts_on: Date.current.beginning_of_week, time_zone: "UTC",
      rrule: "FREQ=DAILY", start_time: "18:00", duration_minutes: 60, tracks_done: true)
  end

  before do
    admin.update!(time_zone: "UTC", time_format: "24h", first_weekday: 1, locale: "en")
    series
  end

  %w[light dark].each do |theme|
    it "has no axe violations in the #{theme} theme" do
      admin.update!(theme:)
      sign_in_through_form admin
      [planner_calendar_path(view: "month"), planner_calendar_path(view: "week"), planner_calendar_path(view: "day"), planner_agenda_path(view: "week")].each do |path|
        visit path
        assert_text "Gym", wait: 5
        assert_accessible
      end
      visit planner_series_occurrence_path(series, Date.current.iso8601)
      assert_text "Bring a towel"
      assert_accessible
      visit edit_planner_series_occurrence_path(series, Date.current.iso8601)
      assert_accessible
    end
  end

  it "marks an occurrence as repeating, opens it in the dialog and saves nothing by looking" do
    sign_in_through_form admin
    visit planner_agenda_path(view: "day")
    assert_text "18:00–19:00"
    assert_selector "span[role=img][aria-label=Repeats]"
    click_link "Gym"
    within("#item-dialog") { assert_text "Bring a towel" }
    assert_equal 0, Planner::Event.where(series_id: series.id).count
  end

  it "fits a 320 px screen" do
    sign_in_through_form admin
    page.current_window.resize_to(320, 640)
    visit planner_agenda_path(view: "week")
    assert_fits_small_screen
    visit planner_calendar_path(view: "day")
    assert_fits_small_screen
    visit planner_series_occurrence_path(series, Date.current.iso8601)
    assert_fits_small_screen
  end

  it "saves an occurrence when its box is ticked in the agenda, and only that one" do
    sign_in_through_form admin
    visit planner_agenda_path(view: "week")
    gym_boxes = "input[type=checkbox][aria-label='#{I18n.t("planner.calendars.show.done_label", title: "Gym")}']"
    find(gym_boxes, match: :first).click
    assert_selector "#{gym_boxes}[checked]", wait: 5
    assert_equal 1, Planner::Event.where(series_id: series.id).count
    assert Planner::Event.find_by!(series_id: series.id).done?
    assert_equal 6, all("#{gym_boxes}:not([checked])").size
  end

  it "links an unsaved occurrence from its dialog, which saves it and stays open with the Links section" do
    sign_in_through_form admin
    visit planner_agenda_path(view: "day")
    click_link "Gym"
    within("#item-dialog") do
      assert_no_selector "#links-section"
      click_button I18n.t("core.ui.links_section.add")
      assert_selector "#links-section", wait: 5
      assert_no_selector "#links-placeholder"
    end
    assert_equal 1, Planner::Event.where(series_id: series.id).count
  end

  it "ticks an unsaved occurrence from its dialog, which saves it and shows the Links section" do
    sign_in_through_form admin
    visit planner_agenda_path(view: "day")
    click_link "Gym"
    within("#item-dialog") do
      assert_selector "#links-placeholder"
      find("input[aria-label='#{I18n.t("planner.calendars.show.done_label", title: "Gym")}']").click
      assert_selector "input[type=checkbox][checked]", wait: 5
      assert_selector "#links-section"
    end
    assert Planner::Event.find_by!(series_id: series.id).done?
  end

  describe "the repeat fields of the event form" do
    before { sign_in_through_form admin }

    def fill_event(title: "Standup", day: "2026-10-05")
      fill_in "planner_event_title", with: title
      fill_in "planner_event_day", with: Date.parse(day)
    end

    it "shows only the fields the frequency and the end use" do
      visit new_planner_event_path
      assert_no_selector "#repeat-weekdays"
      assert_no_selector "#repeat-monthly"
      assert_no_selector "#repeat-ends"
      select I18n.t("planner.repeat.frequencies.weekly"), from: "repeat_frequency"
      assert_selector "#repeat-weekdays"
      assert_no_selector "#repeat-monthly"
      assert_selector "#repeat-ends"
      assert_no_selector "#repeat_until_on"
      choose I18n.t("planner.repeat.ends.until")
      assert_selector "#repeat_until_on"
      assert_no_selector "#repeat_count"
      choose I18n.t("planner.repeat.ends.count")
      assert_selector "#repeat_count"
      assert_no_selector "#repeat_until_on"
      select I18n.t("planner.repeat.frequencies.monthly"), from: "repeat_frequency"
      assert_selector "#repeat-monthly"
      assert_no_selector "#repeat-weekdays"
      select I18n.t("planner.repeat.frequencies.never"), from: "repeat_frequency"
      assert_no_selector "#repeat-ends"
    end

    it "reads the rule back in words, in a polite live region, as it changes" do
      visit new_planner_event_path
      fill_event
      assert_selector "[data-repeat-fields-target=summary][aria-live=polite]", text: "", visible: :all
      select I18n.t("planner.repeat.frequencies.weekly"), from: "repeat_frequency"
      assert_selector "[data-repeat-fields-target=summary]", text: "Every week on Mon", wait: 5
      check "Wednesday"
      assert_selector "[data-repeat-fields-target=summary]", text: "Every week on Mon, Wed", wait: 5
      fill_in "repeat_interval", with: 2
      assert_selector "[data-repeat-fields-target=summary]", text: "Every 2 weeks on Mon, Wed", wait: 5
      choose I18n.t("planner.repeat.ends.count")
      fill_in "repeat_count", with: 6
      assert_selector "[data-repeat-fields-target=summary]", text: "Every 2 weeks on Mon, Wed, 6 times", wait: 5
      fill_in "planner_event_day", with: Date.new(2026, 10, 7)
      uncheck "Monday"
      assert_selector "[data-repeat-fields-target=summary]", text: "Every 2 weeks on Wed, 6 times", wait: 5
    end

    it "makes a series from the form and shows its occurrences" do
      visit new_planner_event_path
      fill_event(title: "Standup", day: Date.current.beginning_of_week.iso8601)
      select I18n.t("planner.repeat.frequencies.weekly"), from: "repeat_frequency"
      check "Wednesday"
      click_button I18n.t("planner.kinds.event.submit")
      assert_text I18n.t("planner.kinds.event.created")
      series = Planner::Series.find_by!(title: "Standup")
      assert_equal "FREQ=WEEKLY;BYDAY=MO,WE", series.rrule
      assert_equal 0, Planner::Event.where(title: "Standup").count
      visit planner_agenda_path(view: "week")
      assert_selector "a", text: "Standup", minimum: 2
    end

    it "keeps what was typed and says what is wrong, in the summary of errors" do
      visit new_planner_event_path
      fill_event
      select I18n.t("planner.repeat.frequencies.daily"), from: "repeat_frequency"
      fill_in "repeat_interval", with: 3
      choose I18n.t("planner.repeat.ends.until")
      fill_in "repeat_until_on", with: Date.new(2026, 10, 1)
      click_button I18n.t("planner.kinds.event.submit")
      assert_selector "#error-summary a[href='#repeat_until_on']"
      find("#error-summary a[href='#repeat_until_on']").click
      assert_equal "repeat_until_on", evaluate_script("document.activeElement.id")
      assert_equal ["daily", "3", "standup"], [find("#repeat_frequency").value, find("#repeat_interval").value, find("#planner_event_title").value.downcase]
      assert_selector "#repeat-ends"
    end

    %w[light dark].each do |theme|
      it "has no axe violations in the #{theme} theme" do
        admin.update!(theme:)
        visit new_planner_event_path
        assert_accessible
        select I18n.t("planner.repeat.frequencies.weekly"), from: "repeat_frequency"
        choose I18n.t("planner.repeat.ends.until")
        assert_accessible
        select I18n.t("planner.repeat.frequencies.monthly"), from: "repeat_frequency"
        choose I18n.t("planner.repeat.ends.count")
        assert_accessible
        fill_event
        fill_in "repeat_count", with: 3
        choose I18n.t("planner.repeat.ends.until")
        fill_in "repeat_until_on", with: Date.new(2026, 10, 1)
        click_button I18n.t("planner.kinds.event.submit")
        assert_selector "#error-summary"
        assert_accessible
      end
    end

    it "fits a 320 px screen" do
      page.current_window.resize_to(320, 640)
      visit new_planner_event_path
      assert_fits_small_screen
      select I18n.t("planner.repeat.frequencies.weekly"), from: "repeat_frequency"
      choose I18n.t("planner.repeat.ends.until")
      assert_fits_small_screen
      select I18n.t("planner.repeat.frequencies.monthly"), from: "repeat_frequency"
      assert_fits_small_screen
    end

    it "works from the dialog too" do
      visit planner_calendar_path(view: "month")
      click_link I18n.t("planner.calendars.show.new")
      within("#item-dialog") do
        fill_in "planner_event_title", with: "Rent"
        select I18n.t("planner.repeat.frequencies.monthly"), from: "repeat_frequency"
        click_button I18n.t("planner.kinds.event.submit")
      end
      assert_no_selector "#item-dialog[open]", wait: 5
      assert_equal 1, Planner::Series.where(title: "Rent").count
    end
  end

  describe "editing an occurrence for more than itself" do
    let(:rent) do
      Planner::Series.create!(user: admin, title: "Flat rent", starts_on: Date.current.beginning_of_month, time_zone: "UTC", rrule: "FREQ=MONTHLY;BYMONTHDAY=#{Date.current.beginning_of_month.day}",
        start_time: "09:00", duration_minutes: 60)
    end
    let(:next_month) { Date.current.beginning_of_month.next_month }

    before do
      rent
      sign_in_through_form admin
    end

    it "moves the day for good from the dialog: this and following, with a new day" do
      visit planner_calendar_path(view: "day", date: next_month.iso8601)
      click_link "Flat rent"
      within("#item-dialog") do
        click_link I18n.t("planner.kinds.event.edit")
        fill_in "planner_event_day", with: next_month + 9
        assert_selector "fieldset#apply-scope"
        choose I18n.t("planner.series.scope.following")
        click_button I18n.t("planner.kinds.event.submit")
      end
      assert_no_selector "#item-dialog[open]", wait: 5
      assert_equal [next_month + 9], Planner::Series.where(chain_id: rent.id).pluck(:starts_on)
      assert_equal next_month - 1, rent.reload.ends_on
      visit planner_calendar_path(view: "day", date: (next_month + 9).iso8601)
      assert_text "Flat rent"
      visit planner_calendar_path(view: "day", date: next_month.iso8601)
      assert_no_text "Flat rent"
    end

    it "removes this and the following events from the delete confirmation, which asks which ones" do
      visit edit_planner_series_occurrence_path(rent, next_month.iso8601)
      click_button I18n.t("planner.kinds.event.delete")
      within("#delete-item") do
        assert_selector "fieldset#delete-scope input[type=radio]", count: 4
        assert_selector "input[value=this][checked]"
        choose I18n.t("planner.series.scope.following")
        click_button I18n.t("planner.kinds.event.delete_confirm")
      end
      assert_text I18n.t("planner.series.deleted.following")
      assert_equal next_month - 1, rent.reload.ends_on
    end

    it "turns the rule off for this event, and the day off for all of them" do
      visit edit_planner_series_occurrence_path(rent, next_month.iso8601)
      assert_selector "input[value=this][checked]"
      assert_selector "#repeat_frequency:disabled"
      assert_no_selector "#planner_event_day:disabled"
      choose I18n.t("planner.series.scope.following")
      assert_no_selector "#repeat_frequency:disabled"
      assert_no_selector "#planner_event_day:disabled"
      choose I18n.t("planner.series.scope.all")
      assert_no_selector "#repeat_frequency:disabled"
      assert_selector "#planner_event_day:disabled"
      choose I18n.t("planner.series.scope.this")
      assert_selector "#repeat_frequency:disabled"
      assert_no_selector "#planner_event_day:disabled"
    end

    it "fits a 320 px screen and has no axe violations in either theme" do
      page.current_window.resize_to(320, 640)
      visit edit_planner_series_occurrence_path(rent, next_month.iso8601)
      assert_fits_small_screen
      %w[light dark].each do |theme|
        admin.update!(theme:)
        visit edit_planner_series_occurrence_path(rent, next_month.iso8601)
        assert_accessible
        click_button I18n.t("planner.kinds.event.delete")
        sleep 0.4
        assert_accessible(within: "#delete-item")
      end
    end
  end

  describe "the weekdays of an occurrence" do
    let(:standup) do
      Planner::Series.create!(user: admin, title: "Standup", starts_on: Date.current.beginning_of_week, time_zone: "UTC",
        rrule: "FREQ=WEEKLY;BYDAY=MO,WE,FR", start_time: "09:00", duration_minutes: 15)
    end
    let(:monday) { Date.current.beginning_of_week + 7 }

    before do
      standup
      sign_in_through_form admin
    end

    # The browser's own time input depends on its language, so the value is set
    # directly.
    def set_time(id, value)
      page.execute_script("const field = document.getElementById(arguments[0]); field.value = arguments[1]; field.dispatchEvent(new Event('input', {bubbles: true}))", id, value)
    end

    it "stay as the rule says when the day changes, and for this event the day and the time move on their own" do
      visit edit_planner_series_occurrence_path(standup, monday.iso8601)
      assert_selector "input[name='repeat[weekdays][]']:checked", count: 3, visible: :all
      fill_in "planner_event_day", with: monday + 1
      set_time "planner_event_start_time", "19:30"
      set_time "planner_event_end_time", "20:00"
      assert_selector "input[name='repeat[weekdays][]']:checked", count: 3, visible: :all
      click_button I18n.t("planner.kinds.event.submit")
      assert_text I18n.t("planner.kinds.event.updated")
      moved = Planner::Event.find_by!(series_id: standup.id)
      assert_equal [monday, monday + 1, "19:30"], [moved.occurrence_on, moved.day, moved.start_time]
      assert_equal "FREQ=WEEKLY;BYDAY=MO,WE,FR", standup.reload.rrule
    end

    it "stay as the rule says for the following events too, from a new day" do
      visit edit_planner_series_occurrence_path(standup, monday.iso8601)
      choose I18n.t("planner.series.scope.following")
      fill_in "planner_event_day", with: monday + 1
      assert_selector "input[name='repeat[weekdays][]']:checked", count: 3, visible: :all
    end

    it "follow the day on the form of a new event, until one is ticked by hand" do
      visit new_planner_event_path
      select I18n.t("planner.repeat.frequencies.weekly"), from: "repeat_frequency"
      fill_in "planner_event_day", with: Date.current.beginning_of_week + 10
      assert_selector "input[name='repeat[weekdays][]']:checked", count: 1
      assert_selector "input[name='repeat[weekdays][]'][value=TH]:checked"
    end
  end

  describe "the trash" do
    before { sign_in_through_form admin }

    def trash_the_series
      Planner::Recurrence::Delete.new(series:, item: series.occurrence(Date.current.beginning_of_week), scope: "all").call
    end

    it "holds a series as one row that restores with a click, and the series comes back to the agenda" do
      series.materialize(Date.current.beginning_of_week + 1)
      trash_the_series
      visit planner_agenda_path(view: "week")
      assert_no_text "Gym"
      visit planner_trash_path
      assert_selector "li#trashed_series_#{series.id}", text: "Series: Gym (every day)"
      assert_selector "main ol > li", text: "Gym", count: 1
      click_button "#{I18n.t("planner.trashes.show.restore")} Gym"
      assert_text "“Gym” restored."
      assert_no_selector "li#trashed_series_#{series.id}"
      visit planner_agenda_path(view: "week")
      assert_text "Gym"
    end

    %w[light dark].each do |theme|
      it "has no axe violations in the #{theme} theme, and fits 320 px" do
        admin.update!(theme:)
        trash_the_series
        visit planner_trash_path
        assert_accessible
        page.current_window.resize_to(320, 640)
        visit planner_trash_path
        assert_fits_small_screen
      end
    end
  end
end

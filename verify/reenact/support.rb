# 재현 스크립트들이 함께 쓰는 것. Proven은 전혀 쓰지 않는다.
#   bin/rails runner -e test <스크립트> <trace.json> <깨졌다는 성질>
require "json"

module Reenact
  module_function

  def trace
    @trace ||= JSON.parse(File.read(ARGV.fetch(0)))
  end

  def recipe
    trace.fetch("recipe")
  end

  # 걸음마다 그 앞에서 부른다. 반례가 '걸음과 걸음 사이에 시간이 흘러야' 나타나는 것이면(보고서의 pauses, 또는
  # 걸음마다 1초를 두었다는 manner), Proven이 그 반례를 찾을 때 둔 시간만큼 실제로 기다린다. 그렇지 않은 반례에서는
  # 아무것도 하지 않는다.
  def pause
    if (pauses = trace["pauses"]) then sleep(pauses.first.fetch("gap") / 1_000_000.0)
    elsif manner["kind"] == "apart" then sleep(manner.fetch("amount"))
    end
  end

  # 반례를 어떤 식으로 실행해 찾았는지(보고서의 manner). 없으면 빈 해시.
  def manner
    trace["manner"] || {}
  end

  # 첫 줄(setup)보다 먼저 부른다. 반례가 '언제 시작하느냐'에 달린 것이면 실제 시계가 그런 때가 되기를 기다린다:
  # 초의 뒷부분에서 시작한 실행(late)이면 실제 시계의 초 아래가 그만큼 지났을 때까지, 시계를 어느 초에 맞추고
  # 시작한 실행(starts_at)이면 실제 시계의 초가 그 초가 될 때까지(분 안의 몇 초인지만 맞춘다).
  def start
    if manner["kind"] == "late"
      sleep 0.005 until (Time.now.to_f % 1).between?(manner.fetch("amount") / 1_000_000.0, 0.9)
    elsif manner["starts_at"]
      second = Time.iso8601(manner["starts_at"]).sec
      sleep 0.005 until Time.now.sec == second && Time.now.usec < 200_000
    end
  end

  # 같은 초 안에서만 나타나는 반례(보고서의 apart: false)를 밟기 전에: 실제 시계가 초의 앞부분에 올 때까지 기다린다.
  def early_in_a_second
    sleep 0.005 until Time.now.usec < 300_000
  end

  # 보고서에 적힌 시각 인자({"time": 나노초, "offset" 또는 "zone": ...})를 Time으로.
  def time(encoded)
    seconds, nanoseconds = encoded.fetch("time").divmod(1_000_000_000)
    Time.at(seconds, nanoseconds, :nsec).utc
  end

  def property
    ARGV.fetch(1)
  end

  # 걸음 +step+이 받은 인자 +name+. 실행할 때마다 새로 뽑히는 값(uuid인 id, 토큰)이면 보고서에 적힌 값은 Proven의 실행에서
  # 뽑힌 것이라 여기에는 없다. 그런 인자에는 보고서가 그 값이 있던 자리를 적어 둔다(stood: 어느 표의 몇 번째 행(rowid)의 어느 열).
  # 그 자리에 이 실행에서 생긴 값을 읽어 돌려준다. 그런 인자가 아니면 적힌 값 그대로.
  def given(step, name)
    place = (step["stood"] || {})[name]
    place ? value_at(place) : step.fetch("args").fetch(name)
  end

  def empty!(*models)
    abort "DB가 비어 있지 않습니다" unless models.all? { |model| model.unscoped.count.zero? }
  end

  # 보고서의 자리(어느 표의 몇 번째 행(rowid)의 어느 열)에 이 실행에서 있는 값.
  def value_at(place)
    connection = ActiveRecord::Base.connection
    connection.select_value(
      "SELECT #{connection.quote_column_name(place.fetch("column"))} FROM #{connection.quote_table_name(place.fetch("table"))} " \
      "WHERE rowid = #{Integer(place.fetch("rowid"))}"
    )
  end

  # 큐에서 기다리는 작업 하나를, 워커가 하듯이 꺼내 실행한다. 작업이 실행할 때마다 새로 뽑히는 값(토큰)을 받았으면 보고서에 적힌
  # 값은 여기에 없다: 보고서가 그 값이 있던 자리를 적어 두므로(stood), 그 자리에 이 실행에서 있는 값을 받은 작업을 찾는다.
  # 작업이 레코드를 받았으면 큐에는 그 레코드의 주소(GlobalID)가 적혀 있다. 그때 보고서의 자리는 그 레코드의 id가 적힌 자리이고
  # 어느 모델의 것인지도 적혀 있다("record"): 그 자리의 id를 가진 레코드를 앱에서 찾아, 앱이 내주는 그 레코드의 주소로 바꾼다.
  def work(step)
    queue = ActiveJob::Base.queue_adapter
    stood = step["stood"] || {}
    here = lambda do |value|
      case value
      when String
        place = stood[value]
        if place.nil? then value
        elsif place["record"] then address_at(place)
        else value_at(place)
        end
      when Array then value.map(&here)
      when Hash then value.transform_values(&here)
      else value
      end
    end
    arguments = here.call(step.fetch("arguments"))
    entry = queue.enqueued_jobs.find { |job| job["job_class"] == step.fetch("job") && job["arguments"] == arguments }
    abort "큐에 그런 작업이 없습니다: #{step.inspect}" unless entry
    queue.enqueued_jobs.delete(entry)
    ActiveJob::Base.execute(entry.select { |key, _| key.is_a?(String) })
  end

  # 보고서의 자리에 id가 적힌 레코드의, 이 실행에서의 주소(GlobalID). 표에 적힌 꼴(16바이트일 수도 있다)은 모델에게 읽게 한다.
  def address_at(place)
    connection = ActiveRecord::Base.connection
    model = place.fetch("record").constantize
    kept = "SELECT #{connection.quote_column_name(place.fetch("column"))} FROM #{connection.quote_table_name(place.fetch("table"))} " \
           "WHERE rowid = #{Integer(place.fetch("rowid"))}"
    model.unscoped.find_by!("#{connection.quote_column_name(model.primary_key)} = (#{kept})").to_global_id.to_s
  end

  # 큐에서 기다리는 그 종류의 작업 수.
  def waiting(job_class)
    ActiveJob::Base.queue_adapter.enqueued_jobs.count { |job| job["job_class"] == job_class }
  end

  def done(violated)
    puts JSON.generate(violated: violated ? true : false)
  end
end

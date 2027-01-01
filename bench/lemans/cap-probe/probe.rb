# Manual probe: does dropping trigger clauses at the 1,024-char cap cost selection?
# Spends real calls (OPENROUTER_API_KEY). Needs Lens::Selection from #47: set
# SELECTION=path/to/selection.rb. Run from this directory.
# usage: ruby probe.rb MODEL SHUFFLES
require File.expand_path("../../../lib/lens", __dir__); require File.expand_path(ENV.fetch("SELECTION"))
require "net/http"; require "json"
S=Lens::Selection; ROOT=File.expand_path("..", __dir__)
CAP=1024
def even(name:, body:, framing:)
  lead="#{name.split('-').map(&:capitalize).join(' ')} skill: a pre-response verification checklist. Use when the conversation involves "
  tail=" Applies when the agent is acting as #{framing}. #{Lens::Description::NOTE}"
  ph=Lens::Checklist.score(body).items.filter_map{|i| i.text[Lens::Description::TRIGGER,1]}.map{|p|
    p.gsub(/[*`]/,"").gsub(/\s*\([^)]*\)/,"").gsub(/\s+/," ").sub(/\A(the user is|you are)\s+/i,"").strip}
  CAP.downto(10){|w|
    c=ph.map{|p| p.length<=w ? p : p[0,w+1].sub(/\s+\S*\z/,"").sub(/[,;\s]+\z/,"")}
    d="#{lead}#{c.join('; ')}.#{tail}"; return [d,w,ph.size] if d.length<=CAP}
end
DECOYS=[["python-data-wrangling","Use when cleaning, joining or reshaping tabular data in pandas or Polars."],
["container-deploys","Use when writing Dockerfiles, compose files or Kubernetes manifests, or debugging a container that will not start."],
["css-layout","Use when building or fixing page layout with flexbox, grid or container queries."],
["git-workflow","Use when branching, rebasing, resolving merge conflicts or cleaning up commit history."],
["meeting-notes","Use when turning a transcript into decisions, owners and follow-ups."]].map{|n,d|S::Card.new(name:n,description:d)}
CARDS=%w[lens lens-process lens-app].to_h{|l|
  raw=File.read("#{ROOT}/#{l}/SKILL.md"); body=raw.split(/^---\s*$/).last
  name=raw[/^name: (.+)$/,1]; fr=raw[/acting as (.+?), even when/,1] or abort l
  t=Lens::Description.triggers(body); d0=Lens::Description.derive(name:,body:,framing:fr)
  kept=(1..t.size).select{|n| d0.include?(t.take(n).join("; "))}.max
  d1,w,n=even(name:,body:,framing:fr)
  warn "#{l}: kept #{kept}/#{t.size} len #{d0.size}; even width #{w} items #{n} len #{d1.size}\n  #{d1}"
  [l,{name:,kept:,today:d0,even:d1}]}
exit if ARGV.empty?
model,shuf=ARGV[0],ARGV[1].to_i
rows=File.readlines("prompts.tsv",chomp:true).reject{|l|l.start_with?("#")||l.empty?}.map{|l|l.split("\t",3)}
jobs=[]
rows.each{|c,i,p| (c=="none" ? CARDS.keys : [c]).each{|cast| %i[today even].each{|v| shuf.times{|s| jobs<<{kind:c=="none" ? "none":"item",cast:,item:i.to_i,v:,seed:s,prompt:p}}}}}
q=Queue.new; jobs.each{q<<_1}; q.close; out=Queue.new
12.times.map{Thread.new{ while(j=q.pop)
  c=CARDS[j[:cast]]; cat=S.catalog(DECOYS+[S::Card.new(name:c[:name],description:c[j[:v]])],seed:j[:seed])
  ans=nil
  4.times{|a| begin
    r=Net::HTTP.post(URI("https://openrouter.ai/api/v1/chat/completions"),{model:,temperature:0,max_tokens:30,messages:[{role:"user",content:S.question(cat,j[:prompt])}]}.to_json,"Authorization"=>"Bearer #{ENV.fetch('OPENROUTER_API_KEY')}","Content-Type"=>"application/json")
    ans=JSON.parse(r.body).dig("choices",0,"message","content"); break if ans; warn r.body[0,200]
  rescue => e; warn e.class end; sleep 2*(a+1)}
  pick=ans && S.parse_pick(ans,cat.map(&:name))
  out<<j.merge(answer:ans,pick:,fired:pick==c[:name],listed:j[:item]<=c[:kept])
end}}.each(&:join)
res=[]; res<<out.pop until out.empty?
File.write("picks-#{model.tr('/','_')}.jsonl",res.map(&:to_json).join("\n")+"\n")
f=->(a){"#{a.count{_1[:fired]}}/#{a.size}"}
puts "#{model} errors=#{res.count{_1[:answer].nil?}} invalid=#{res.count{_1[:answer]&&_1[:pick].nil?}}"
it_=res.select{_1[:kind]=="item"}
(CARDS.keys+[nil]).each{|c| %i[today even].each{|v| a=it_.select{(c.nil?||_1[:cast]==c)&&_1[:v]==v}
 puts "%-13s %-6s listed-today %s  dropped-today %s"%[c||"ALL",v,f[a.select{_1[:listed]}],f[a.reject{_1[:listed]}]]}}
%i[today even].each{|v| puts "none controls #{v}: fired #{f[res.select{_1[:kind]=="none"&&_1[:v]==v}]}"}
it_.group_by{[_1[:cast],_1[:item]]}.sort.each{|k,a| t,e=%i[today even].map{|v|a.count{_1[:v]==v&&_1[:fired]}}; puts "  #{k.join('#')} today #{t} even #{e} #{a[0][:listed] ? '' : 'DROPPED'}" if t<shuf||e<shuf}

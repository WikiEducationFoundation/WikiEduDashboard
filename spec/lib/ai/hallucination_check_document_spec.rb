# frozen_string_literal: true

require 'rails_helper'
require "#{Rails.root}/lib/ai/hallucination_check_document"

describe HallucinationCheckDocument do
  # Shaped like MediaWiki parser output: markers link to reference-list
  # entries, whose numbers are rendered by the <ol>.
  let(:html) do
    <<~HTML
      <div class="mw-parser-output">
      <div class="shortdescription">Body of water</div>
      <div class="hatnote">For the song, see River (song).</div>
      <div id="toc" class="toc"><ul><li>1 Notes</li></ul></div>
      <table class="infobox"><tr><td>Founded 1900<sup class="reference"><a href="#cite_note-3"><span class="cite-bracket">[</span>3<span class="cite-bracket">]</span></a></sup></td></tr></table>
      <p>The river is long.<sup class="reference"><a href="#cite_note-Smith-1">[1]</a></sup> It floods.<sup class="reference"><a href="#cite_note-2">[2]</a></sup><sup class="reference"><a href="#cite_note-Smith-1">[1]</a></sup></p>
      <p>It is wide.<sup class="reference"><a href="#cite_note-a">[a]</a></sup></p>
      <h2>Notes</h2>
      <ol class="references">
      <li id="cite_note-a"><span class="mw-cite-backlink"><a href="#cite_ref-a">^</a></span> <span class="reference-text">Measured at the mouth.</span></li>
      </ol>
      <h2>References</h2>
      <ol class="references">
      <li id="cite_note-Smith-1"><span class="mw-cite-backlink">^ <a href="#r1">a</a> <a href="#r2">b</a></span> <span class="reference-text"><cite>Smith, J. (2020). <i>Rivers</i>.</cite></span></li>
      <li id="cite_note-2"><span class="mw-cite-backlink"><a href="#cite_ref-2">^</a></span> <span class="reference-text"><cite>Jones, K. (2019). Floods.</cite></span></li>
      <li id="cite_note-3"><span class="mw-cite-backlink"><a href="#cite_ref-3">^</a></span> <span class="reference-text"><cite>Town history.</cite></span></li>
      </ol>
      </div>
    HTML
  end
  let(:document) { described_class.new(html) }

  it 'keeps the in-text citation markers in the prose' do
    expect(document.text).to include("The river is long.[1] It floods.[2][1]\n")
    expect(document.text).to include('It is wide.[a]')
  end

  it 'writes each reference-list entry after its marker, without backlinks' do
    expect(document.text).to include("[a] Measured at the mouth.\n")
    expect(document.text).to include("[1] Smith, J. (2020). Rivers.\n")
    expect(document.text).to include("[2] Jones, K. (2019). Floods.\n")
    expect(document.text).not_to include('^')
  end

  it 'drops page furniture that is not prose' do
    expect(document.text).to start_with('The river is long.')
  end

  it 'drops tables but keeps the number of a reference cited only there' do
    expect(document.text).not_to include('Founded 1900')
    expect(document.text).to end_with('[3] Town history.')
  end

  it 'counts the reference-list entries' do
    expect(document.reference_count).to eq(4)
  end

  it 'numbers an entry no marker links to by its place in the list' do
    unlinked = '<p>Text.</p><ol class="references"><li id="x">One.</li><li id="y">Two.</li></ol>'
    expect(described_class.new(unlinked).text).to eq("Text.\n[1] One.\n[2] Two.")
  end

  it 'gives empty text for empty HTML' do
    expect(described_class.new(nil).text).to eq('')
  end
end

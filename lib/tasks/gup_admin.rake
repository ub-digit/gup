require 'json'
require 'rest-client'
require 'stringio'
require 'uri'

namespace :gup_admin do
  desc "Send publication types to GUP admin index manager"
  task :index_publication_types => :environment do
    backend_url, index_manager_url, api_key = %w[
      GUP_BACKEND_BASE_URL
      GUP_ADMIN_INDEX_MANAGER_BASE_URL
      GUP_ADMIN_INDEX_MANAGER_API_KEY
    ].map do |name|
      value = ENV[name]
      raise "Set #{name} to run this task" if value.nil? || value.strip.empty?

      value
    end

    export_url = "#{backend_url.sub(%r{/+\z}, '')}/v1/publication_types/export"
    request_name = 'GUP publication types export GET'
    export = RestClient.get(export_url, accept: :json)
    payload = JSON.parse(export.body)
    publication_types = payload['publication_types'] if payload.is_a?(Hash)
    unless publication_types.is_a?(Array)
      raise 'Publication types export must contain a publication_types array'
    end

    index_url = URI.parse("#{index_manager_url.sub(%r{/+\z}, '')}/api/index_publication_types")
    index_url.query = URI.encode_www_form(api_key: api_key)
    request_name = 'GUP Admin index manager PUT /api/index_publication_types'
    RestClient::Request.execute(
      method: :put,
      url: index_url.to_s,
      payload: JSON.generate(api_key: api_key, data: publication_types),
      headers: { content_type: :json, accept: :json },
      max_redirects: 0,
      # Keep the query string and payload out of RestClient's global log.
      log: StringIO.new
    )
    puts "Sent #{publication_types.length} publication types to GUP admin index manager."
  rescue JSON::ParserError
    raise 'Publication types export returned invalid JSON', cause: nil
  rescue RestClient::Exception => error
    raise "#{request_name} failed (#{error.http_code || error.class})", cause: nil
  end

  desc "Put publications to GUP admin index manager"
  task :index_all_publications => :environment do
    limit = ENV['LIMIT']
    offset = ENV['OFFSET']
    exit if limit.blank? || offset.blank?

    GupAdminPublication.index_all limit: limit.to_i, offset: offset.to_i
  end

  desc "Put persons to GUP admin index manager"
  task :index_all_persons => :environment do
    limit = ENV['LIMIT']
    offset = ENV['OFFSET']
    exit if limit.blank? || offset.blank?

    GupAdminPerson.index_all limit: limit.to_i, offset: offset.to_i
  end

  desc "Put organisations to GUP admin backend"
  task :index_all_organisations => :environment do
    GupAdminOrganisation.index_all
  end

  desc "Sync updated publications with GUP admin"
  task :sync_updated_publications => :environment do
    days = ENV['DAYS']
    exit if days.blank?
    GupAdminPublication.sync_updated days: days.to_i
  end

  desc "Sync deleted publications with GUP admin"
  task :sync_deleted_publications => :environment do
    days = ENV['DAYS']
    exit if days.blank?
    GupAdminPublication.sync_deleted days: days.to_i
  end

  desc "Sync updated projects with GUP admin"
  task :sync_updated_projects => :environment do
    days = ENV['DAYS']
    exit if days.blank?
    GupAdminProject.sync_updated days: days.to_i
  end

  desc "Sync deleted projects with GUP admin"
  task :sync_deleted_projects => :environment do
    days = ENV['DAYS']
    exit if days.blank?
    GupAdminProject.sync_deleted days: days.to_i
  end

  desc "Put all projects to GUP admin index manager"
  task :index_all_projects => :environment do
    GupAdminProject.index_all
  end

  desc "Put all series to GUP admin index manager"
    task :index_all_series => :environment do
    GupAdminSeries.index_all
  end

  desc "Index all projects and series in GUP admin"
  task :index_all_projects_and_series => :environment do
    puts "Indexing projects..."
    GupAdminProject.index_all

    puts "Indexing series..."
    GupAdminSeries.index_all

    puts "Finished indexing projects and series."
  end

#  desc "Reindex all projects in GUP admin"
#  task :reindex_projects => :environment do
#    puts "Reindexing projects..."
#
#    GupAdminProject.index_all
#
#    puts "Projects indexed."
#  end

	desc "Reindex all projects in GUP admin"
	task :reindex_projects => :environment do
	  puts "Reindexing projects..."

	  GupAdminProject.index_all

	  puts "Projects reindexed."
	end

	desc "Reindex all series in GUP admin"
	task :reindex_series => :environment do
	  puts "Reindexing series..."

	  GupAdminSeries.index_all

	  puts "Series reindexed."
	end


  desc "Match publications with scopus documents"
  task :match_publications => :environment do
    in_file = ENV['IN']
    out_file = ENV['OUT']
    source = ENV['SOURCE']
    File.open(out_file, "w") do |out_line|
      File.open(in_file).each do |in_line|
        data = JSON.parse(in_line)
        ["doi", source].each do |code|
          data = get_matched_publications data, code
        end
        print data.inspect + "\n"
        out_line.write data.inspect + "\n"
      end
    end
  end

  desc "Prepare calls to GUP Admin"
  task :prepare_gup_admin_calls_for_scopus => :environment do
    in_file = ENV['IN']
    base_url = ENV['BASE_URL']
    user = ENV['USER']
    out_dir = ENV['OUT_DIR']

    post_file_line = File.open("#{out_dir}/POST_file.txt", "w")
    post_delete_line = File.open("#{out_dir}/DELETE_file.txt", "w")
    duplicate = 0
    no_match = 0
    scopus_match_no_doi = 0
    scopus_match_with_doi = 0
    doi_match = 0
    both_match = 0
    File.open(in_file).each do |in_line|
      row = eval(in_line)
      if row["doi-check-duplicates"] == 1 || row["scopus-id-check-duplicates"] == 1
        duplicate += 1
        next
      end
      if row["doi-number-of-matches"] == 0 && row["scopus-id-number-of-matches"] == 0
        no_match += 1
        next
      end
      if row["doi-number-of-matches"] == 0 && row["scopus-id-number-of-matches"] == 1 && !row["doi"]
        scopus_match_no_doi += 1
        next
      end
      if row["doi-number-of-matches"] == 0 && row["scopus-id-number-of-matches"] == 1
        scopus_match_with_doi += 1
        create_post_and_delete_row(post_file_line, "scopus", row["scopus-id"], row["scopus-id-matched-publication-id"].first, base_url, user)
      end

      if row["doi-number-of-matches"] == 1 && row["scopus-id-number-of-matches"] == 0
        doi_match += 1
        create_post_and_delete_row(post_file_line, "scopus", row["scopus-id"], row["doi-matched-publication-id"].first, base_url, user)
      end
      if row["doi-number-of-matches"] == 1 && row["scopus-id-number-of-matches"] == 1
        both_match += 1
        create_delete_row(post_delete_line, "scopus", row["scopus-id"], base_url, user)
      end
    end
    post_file_line.close
    post_delete_line.close

    puts "duplicate: #{duplicate}"
    puts "no_match: #{no_match}"
    puts "scopus_match_no_doi: #{scopus_match_no_doi}"
    puts "scopus_match_with_doi: #{scopus_match_with_doi}"
    puts "doi_match: #{ doi_match}"
    puts "both_match: #{both_match}"
  end

  desc "Prepare calls to GUP Admin"
  task :prepare_gup_admin_calls_for_wos => :environment do
    in_file = ENV['IN']
    base_url = ENV['BASE_URL']
    user = ENV['USER']
    out_dir = ENV['OUT_DIR']

    post_file_line = File.open("#{out_dir}/POST_file.txt", "w")
    post_delete_line = File.open("#{out_dir}/DELETE_file.txt", "w")
    duplicate = 0
    no_match = 0
    wos_match_no_doi = 0
    wos_match_with_doi = 0
    doi_match = 0
    both_match = 0
    File.open(in_file).each do |in_line|
      row = eval(in_line)
      if row["doi-check-duplicates"] == 1 || row["isi-id-check-duplicates"] == 1
        duplicate += 1
        next
      end
      if row["doi-number-of-matches"] == 0 && row["isi-id-number-of-matches"] == 0
        no_match += 1
        next
      end
      if row["doi-number-of-matches"] == 0 && row["isi-id-number-of-matches"] == 1 && !row["doi"]
        wos_match_no_doi += 1
        next
      end
      if row["doi-number-of-matches"] == 0 && row["isi-id-number-of-matches"] == 1
        wos_match_with_doi += 1
        create_post_and_delete_row(post_file_line, "WOS", row["isi-id"], row["isi-id-matched-publication-id"].first, base_url, user)
      end

      if row["doi-number-of-matches"] == 1 && row["isi-id-number-of-matches"] == 0
        doi_match += 1
        create_post_and_delete_row(post_file_line, "WOS", row["isi-id"], row["doi-matched-publication-id"].first, base_url, user)
      end
      if row["doi-number-of-matches"] == 1 && row["isi-id-number-of-matches"] == 1
        both_match += 1
        create_delete_row(post_delete_line, "WOS", row["isi-id"], base_url, user)
      end
    end
    post_file_line.close
    post_delete_line.close

    puts "duplicate: #{duplicate}"
    puts "no_match: #{no_match}"
    puts "wos_match_no_doi: #{wos_match_no_doi}"
    puts "wos_match_with_doi: #{wos_match_with_doi}"
    puts "doi_match: #{ doi_match}"
    puts "both_match: #{both_match}"
  end



  def get_matched_publications data, identifier_code
    sql = "select p.id from publications p
    join publication_versions pv on pv.id = p.current_version_id
    join publication_identifiers pi on pi.publication_version_id = pv.id
    where p.deleted_at is null
    and p.published_at is not null
    and pi.identifier_code = ?
    and lower(pi.identifier_value) = lower(?)"

    value = data[identifier_code]
    res = Publication.find_by_sql([sql, identifier_code, value])
    ids = []
    count = 0
    res.each_with_index do |r, index|
      count += 1
      ids << r.id
    end
    data["#{identifier_code}-matched-publication-id"] = ids
    data["#{identifier_code}-number-of-matches"] = count
    data["#{identifier_code}-check-duplicates"] = (count > 1 ? 1 : 0)
    return data
  end

  def create_post_and_delete_row file_line, source, ext_id, gup_id, base_url, user
    file_line.write "curl -X POST " + base_url + "/publications/merge/" + source + "_" + ext_id + "/gup_" + gup_id.to_s + "/" + user + "\n"
    file_line.write "curl -X DELETE " + base_url + "/publications/" + source + "_" + ext_id + "\n"
  end

  def create_delete_row file_line, source, ext_id, base_url, user
    file_line.write "curl -X DELETE " + base_url + "/publications/" + source + "_" + ext_id + "\n"
  end
end

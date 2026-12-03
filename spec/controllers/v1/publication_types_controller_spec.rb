require 'rails_helper'

RSpec.describe V1::PublicationTypesController, type: :controller do

  describe "index" do
    it "should return a list of publication types" do    
      create_list(:publication_type, 3)

      get :index
      
      expect(json["publication_types"]).to_not be nil
      expect(json["publication_types"]).to be_an(Array)
      expect(json["publication_types"].count).to eq 3
    end
  end

  describe "export" do
    it "routes the collection export URL to the export action" do
      expect(get: '/v1/publication_types/export').to route_to(
        controller: 'v1/publication_types', action: 'export', format: :json
      )
    end

    it "returns every table column for every row in ID order" do
      later_type = create(:publication_type, id: 20, has_open_access: false)
      earlier_type = create(:publication_type, id: 10, description_sv: 'Svenska', description_en: 'English')

      get :export

      expected_rows = [earlier_type, later_type].map { |type| type.reload.attributes.as_json }
      expect(response.status).to eq 200
      expect(response.content_type).to eq 'application/json'
      expect(json).to eq('publication_types' => expected_rows)
    end

    it "returns an empty array when the table is empty" do
      get :export

      expect(response.status).to eq 200
      expect(json).to eq('publication_types' => [])
    end
  end

  describe "show" do
    it "should return a publication type for an existing id" do     
      create(:publication_type, id: 123)

      get :show, id: 123
      
      expect(json["publication_type"]).to_not be nil
      expect(json["publication_type"]).to be_an(Hash)
    end

    it "should return an error message for a non existing id" do
      get :show, id: 0
      
      expect(json["error"]).to_not be nil
    end
  end
end

package cmd

import "testing"

func TestUpdateProductRejectsNilProduct(t *testing.T) {
	p := &Product{}

	product, err := p.updateProduct(nil, nil)
	if err == nil {
		t.Fatal("expected an error for a nil product")
	}
	if product != nil {
		t.Fatalf("expected no updated product, got %+v", product)
	}
}
